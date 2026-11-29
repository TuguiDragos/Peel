import Foundation
@testable import PeelCore
import Testing

struct ThemeBookLayoutTests {
    private static let layout = ThemeBookLayout(page: 486)

    @Test func theCardInTheMiddleFacesForwardAtItsWholeSize() {
        let middle = Self.layout.placement(at: 0)

        #expect(middle == ThemeBookLayout.Placement(x: 0, angle: 0, scale: 1, shadow: 1, shade: 0, order: 0))
    }

    @Test func aCardHasTurnedToTheSideHalfwayOut() {
        let right = Self.layout.placement(at: 0.5)
        let left = Self.layout.placement(at: -0.5)

        #expect(right.angle == -ThemeBookLayout.turn)
        #expect(left.angle == ThemeBookLayout.turn)
        #expect(right.scale == Self.layout.placement(at: 1).scale)
        #expect(left.x == -right.x)
    }

    @Test func whereTwoCardsCoverTheSameSpotTheOneDrawnInFrontIsTheNearer() {
        var wrong: [String] = []
        for hundredth in stride(from: 500, through: 600, by: 4) {
            let position = Double(hundredth) / 100
            let shown = (3...8).filter { abs(Double($0) - position) < ThemeBookLayout.reach }
            let places = shown.map { Self.layout.placement(at: Double($0) - position) }
            for one in places.indices {
                for other in places.indices where other > one {
                    let (front, back) = places[one].order > places[other].order
                        ? (places[one], places[other]) : (places[other], places[one])
                    let backSlice = Self.slice(back)
                    for point in Self.slice(front) {
                        guard let behind = Self.depth(of: backSlice, at: point.x), point.z < behind - 0.5
                        else { continue }
                        wrong.append("at \(position), x \(Int(point.x))")
                    }
                }
            }
        }

        #expect(wrong.isEmpty, "\(wrong.count) spots, first \(wrong.prefix(3))")
    }

    @Test func aCardBeyondTheSideWaitsUnderTheSideCard() {
        let side = Self.layout.placement(at: 1)
        let under = Self.layout.placement(at: 1.4)

        #expect(under.x == side.x)
        #expect(under.angle == side.angle)
        #expect(under.scale == side.scale)
        #expect(under.order < side.order)
        #expect(Self.layout.placement(at: 1.5).shadow == 0.5)
        #expect(Self.layout.placement(at: 2).shadow == 0)
    }

    @Test(arguments: [-3.0, -1, -0.2, 28.2, 29, 31])
    func pastEitherEndTheBookGivesLessThanItIsPulledAndNeverAsMuchAsACard(position: Double) {
        let banded = ThemeBookLayout.rubberBanded(position, count: 29)
        let beyond = position < 0 ? -position : position - 28
        let given = position < 0 ? -banded : banded - 28

        #expect(given > 0)
        #expect(given < beyond)
        #expect(given < 0.6)
        #expect(abs(ThemeBookLayout.unbanded(banded, count: 29) - position) < 0.000001)
    }

    @Test func betweenTheEndsTheBookFollowsExactly() {
        #expect(ThemeBookLayout.rubberBanded(12.37, count: 29) == 12.37)
        #expect(ThemeBookLayout.unbanded(12.37, count: 29) == 12.37)
    }

    private static func slice(_ place: ThemeBookLayout.Placement) -> [(x: Double, z: Double)] {
        let radians = place.angle * .pi / 180
        return stride(from: -0.5, through: 0.5, by: 0.01).map { fraction in
            let along = fraction * layout.page * place.scale
            let z = -along * sin(radians)
            return ((place.x + along * cos(radians)) / (1 - z / layout.depth), z)
        }
    }

    private static func depth(of slice: [(x: Double, z: Double)], at x: Double) -> Double? {
        for (from, to) in zip(slice, slice.dropFirst()) where from.x != to.x {
            guard min(from.x, to.x) <= x, x <= max(from.x, to.x) else { continue }
            return from.z + (x - from.x) / (to.x - from.x) * (to.z - from.z)
        }
        return nil
    }
}
