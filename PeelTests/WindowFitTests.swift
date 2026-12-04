import CoreGraphics
@testable import Peel
import Testing

struct WindowFitTests {
    @Test func aWindowWiderThanItsScreenIsBroughtInsideIt() throws {
        let visible = CGRect(x: 0, y: 0, width: 1152, height: 620)
        let fitted = try #require(WindowFit.fitted(CGRect(x: 0, y: 30, width: 1307, height: 528), within: visible))

        #expect(fitted == CGRect(x: 0, y: 30, width: 1152, height: 528))
    }

    @Test func aWindowTallerThanItsScreenIsBroughtInsideIt() throws {
        let visible = CGRect(x: 100, y: 25, width: 1440, height: 640)
        let fitted = try #require(WindowFit.fitted(CGRect(x: 500, y: 10, width: 1307, height: 756), within: visible))

        #expect(fitted == CGRect(x: 233, y: 25, width: 1307, height: 640))
    }

    @Test func aWindowThatFitsKeepsItsPlaceWhereverItIs() {
        let visible = CGRect(x: 0, y: 0, width: 1920, height: 1050)

        #expect(WindowFit.fitted(CGRect(x: 1200, y: 40, width: 1307, height: 756), within: visible) == nil)
    }
}
