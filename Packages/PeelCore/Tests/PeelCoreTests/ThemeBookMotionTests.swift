import Foundation
@testable import PeelCore
import Testing

struct ThemeBookMotionTests {
    @Test func aStillBookStaysWhereItIs() {
        let still = ThemeBookMotion.still(at: 3.2)

        #expect(still.isStill)
        #expect(still.position(at: 0) == 3.2)
        #expect(still.position(at: 100) == 3.2)
        #expect(still.velocity(at: 7) == 0)
    }

    @Test func aNewTargetStartsWhereTheBookIsAndKeepsItsSpeed() {
        let first = ThemeBookMotion.still(at: 3).heading(to: 4, at: 10)
        let second = first.heading(to: 5, at: 10.12)

        #expect(abs(second.position(at: 10.12) - first.position(at: 10.12)) < 0.000001)
        #expect(abs(second.velocity(at: 10.12) - first.velocity(at: 10.12)) < 0.000001)
        #expect(first.velocity(at: 10.12) > 1)
        #expect(second.target == 5)
        #expect(second.isSettled(at: 13))
        #expect(abs(second.position(at: 13) - 5) < 0.001)
    }

    @Test(arguments: [(0.0, 5.0), (1.5, 6), (4.5, 7), (8, 8), (-7, 3)])
    func aThrowStopsOnTheCardItsSpeedCarriesTheBookTo(speed: Double, card: Double) {
        let thrown = ThemeBookMotion.thrown(from: 5.3, velocity: speed, at: 0, count: 29)

        #expect(thrown.target == card)
    }

    @Test func aThrowStopsAtTheEndsAndNoFartherThanSixCards() {
        #expect(ThemeBookMotion.thrown(from: 5, velocity: 100, at: 0, count: 29).target == 11)
        #expect(ThemeBookMotion.thrown(from: 27, velocity: 10, at: 0, count: 29).target == 28)
        #expect(ThemeBookMotion.thrown(from: 0.2, velocity: -6, at: 0, count: 29).target == 0)
        #expect(ThemeBookMotion.thrown(from: -0.4, velocity: 0, at: 0, count: 29).target == 0)
    }

    @Test(arguments: [4.5, 8, 13, 30, -7])
    func aThrowSlowsFromItsSpeedWithoutSpeedingUpOrPassingTheCard(speed: Double) {
        let thrown = ThemeBookMotion.thrown(from: 5.3, velocity: speed, at: 0, count: 29)
        let side: Double = speed < 0 ? -1 : 1
        var slowest = abs(speed)
        var position = 5.3

        #expect(thrown.velocity(at: 0) == speed)
        for step in 1...150 {
            let time = Double(step) / 100
            let now = thrown.position(at: time)
            let speedNow = thrown.velocity(at: time) * side
            #expect(speedNow <= slowest + 0.000001)
            #expect((now - position) * side >= -0.000001)
            #expect((thrown.target - now) * side >= -0.000001)
            slowest = speedNow
            position = now
        }
        #expect(thrown.isSettled(at: 3))
    }

    @Test func aFarJumpTakesLongerThanOneCardButNotTwiceAsLong() {
        let one = ThemeBookMotion.response(across: 1)
        let far = ThemeBookMotion.response(across: 28)

        #expect(far > one)
        #expect(far < one * 2)
    }
}
