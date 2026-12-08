import CoreGraphics
@testable import PeelCore
import Testing

struct HomeArrangementTests {
    @Test(arguments: [CGFloat(1077), 1246, 1693])
    func theSummaryStandsHalfwayBetweenTheSidebarAndTheCardsWithAsMuchRoomAfterThem(width: CGFloat) {
        let arrangement = Self.arranged(width: width)
        let summary = Self.summary(of: arrangement)
        let cards = Self.cards(of: arrangement)

        #expect(abs((cards.minX - summary.maxX) - summary.minX) < 0.001)
        #expect(abs((width - cards.maxX) - summary.minX) < 0.001)
    }

    @Test func theCardsTakeTheirWidestBeforeTheRoomAroundThemGrows() {
        let arrangement = Self.arranged(width: 1077)

        #expect(Self.summary(of: arrangement) == CGRect(x: 47, y: 165, width: 304, height: 508))
        #expect(Self.cards(of: arrangement) == CGRect(x: 398, y: 162.5, width: 632, height: 513))
    }

    @Test func aNarrowPageKeepsRoomForTheTapesBesideTheCards() {
        let arrangement = Self.arranged(width: 900)

        #expect(Self.summary(of: arrangement).minX == 44)
        #expect(Self.cards(of: arrangement).minX == 392)
        #expect(Self.cards(of: arrangement).width == 464)
    }

    @Test(arguments: [CGFloat(554), 452])
    func theSummaryAndTheCardsShareTheMiddleOfThePage(summaryHeight: CGFloat) {
        let arrangement = HomeArrangement(
            page: CGSize(width: 1246, height: 838), summaryHeight: summaryHeight, permissionsHeight: 557
        )

        #expect(Self.summary(of: arrangement).midY == 419)
        #expect(Self.cards(of: arrangement).midY == 419)
        #expect(arrangement.size == CGSize(width: 1246, height: 838))
    }

    @Test func theHalvesStandOnTheMiddleOfTheWholeWindowUnderItsTitleBar() {
        let arrangement = HomeArrangement(
            page: CGSize(width: 1246, height: 838), barHeight: 52, summaryHeight: 554, permissionsHeight: 557
        )

        #expect(Self.summary(of: arrangement).midY + 52 == CGFloat(838 + 52) / 2)
        #expect(Self.cards(of: arrangement).midY + 52 == CGFloat(838 + 52) / 2)
        #expect(arrangement.size == CGSize(width: 1246, height: 838))
    }

    @Test func aPageWithTooLittleRoomAboveKeepsItsTopUnderTheTitleBar() {
        let arrangement = HomeArrangement(
            page: CGSize(width: 1246, height: 600), barHeight: 52, summaryHeight: 554, permissionsHeight: 557
        )

        #expect(min(arrangement.summary.minY, arrangement.permissions.minY) == 0)
        #expect(Self.summary(of: arrangement).midY == Self.cards(of: arrangement).midY)
        #expect(arrangement.size == CGSize(width: 1246, height: 600))
    }

    @Test func stackedTheyStandOnTheMiddleOfTheWholeWindowToo() {
        let arrangement = HomeArrangement(
            page: CGSize(width: 800, height: 1400), barHeight: 52, summaryHeight: 554, permissionsHeight: 557
        )

        #expect(arrangement.summary.minY + 52 == 1452 - (arrangement.permissions.maxY + 52))
        #expect(arrangement.size == CGSize(width: 800, height: 1400))
    }

    @Test func aPageTooShortGrowsToHoldBothWithTheirRoomAboveAndBelow() {
        let arrangement = HomeArrangement(
            page: CGSize(width: 1246, height: 400), summaryHeight: 554, permissionsHeight: 557
        )

        #expect(arrangement.size == CGSize(width: 1246, height: 570.5))
        #expect(arrangement.summary.minY == 0)
        #expect(arrangement.permissions.maxY == 570.5)
        #expect(Self.summary(of: arrangement).midY == Self.cards(of: arrangement).midY)
    }

    @Test func theHalvesStandSideBySideOnlyWhereTheNarrowestCardsFitWithRoomForTheTapes() {
        let beside = Self.arranged(width: 828)
        let stacked = Self.arranged(width: 827)

        #expect(Self.cards(of: beside).width == 392)
        #expect(Self.summary(of: beside).minX == 44)
        #expect(beside.permissions.minY < beside.summary.maxY)
        #expect(stacked.permissions.minY == stacked.summary.maxY)
    }

    @Test func belowThatWidthTheSummaryStandsAboveTheCardsBothCentered() {
        let arrangement = HomeArrangement(
            page: CGSize(width: 800, height: 1400), summaryHeight: 554, permissionsHeight: 557
        )

        #expect(arrangement.summary == CGRect(x: 220, y: 144.5, width: 360, height: 554))
        #expect(arrangement.permissions == CGRect(x: 40, y: 698.5, width: 720, height: 557))
        #expect(arrangement.size == CGSize(width: 800, height: 1400))
    }

    private static func arranged(width: CGFloat) -> HomeArrangement {
        HomeArrangement(page: CGSize(width: width, height: 838), summaryHeight: 554, permissionsHeight: 557)
    }

    private static func summary(of arrangement: HomeArrangement) -> CGRect {
        inside(arrangement.summary, HomeArrangement.summaryMargins)
    }

    private static func cards(of arrangement: HomeArrangement) -> CGRect {
        inside(arrangement.permissions, HomeArrangement.permissionsMargins)
    }

    private static func inside(_ frame: CGRect, _ margins: HomeArrangement.Margins) -> CGRect {
        CGRect(
            x: frame.minX + margins.sides,
            y: frame.minY + margins.top,
            width: frame.width - 2 * margins.sides,
            height: frame.height - margins.top - margins.bottom
        )
    }
}
