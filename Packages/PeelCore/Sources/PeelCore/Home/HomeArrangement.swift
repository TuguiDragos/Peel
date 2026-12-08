public import CoreGraphics

public struct HomeArrangement: Equatable, Sendable {
    public struct Margins: Equatable, Sendable {
        public let top: CGFloat
        public let sides: CGFloat
        public let bottom: CGFloat
    }

    public static let summaryWidth: CGFloat = 360
    public static let summaryMargins = Margins(top: 26, sides: 28, bottom: 20)
    public static let permissionsWidths: ClosedRange<CGFloat> = 480...720
    public static let permissionsMargins = Margins(top: 10, sides: 44, bottom: 34)

    public let summary: CGRect
    public let permissions: CGRect
    public let size: CGSize

    /// `barHeight` is the title bar above `page`: the halves stand on the middle of the whole window, never under it.
    public init(page: CGSize, barHeight: CGFloat = 0, summaryHeight: CGFloat, permissionsHeight: CGFloat) {
        let permissionsWidth = Self.permissionsWidth(onAPageOf: page.width)
        guard Self.standSideBySide(onAPageOf: page.width) else {
            let height = max(page.height, summaryHeight + permissionsHeight)
            let top = max(0, (height - summaryHeight - permissionsHeight - barHeight) / 2)
            summary = CGRect(
                x: (page.width - Self.summaryWidth) / 2, y: top, width: Self.summaryWidth, height: summaryHeight
            )
            permissions = CGRect(
                x: (page.width - permissionsWidth) / 2,
                y: top + summaryHeight,
                width: permissionsWidth,
                height: permissionsHeight
            )
            size = CGSize(width: page.width, height: height)
            return
        }
        let summaryMargins = Self.summaryMargins
        let permissionsMargins = Self.permissionsMargins
        let cardsWidth = permissionsWidth - 2 * permissionsMargins.sides
        let room = (page.width - Self.summaryContentWidth - cardsWidth) / 3
        let summaryContentHeight = summaryHeight - summaryMargins.top - summaryMargins.bottom
        let cardsHeight = permissionsHeight - permissionsMargins.top - permissionsMargins.bottom
        let above = max(summaryContentHeight / 2 + summaryMargins.top, cardsHeight / 2 + permissionsMargins.top)
        let below = max(summaryContentHeight / 2 + summaryMargins.bottom, cardsHeight / 2 + permissionsMargins.bottom)
        let height = max(page.height, above + below)
        let middle = min(max((height - barHeight) / 2, above), height - below)
        summary = CGRect(
            x: room - summaryMargins.sides,
            y: middle - summaryContentHeight / 2 - summaryMargins.top,
            width: Self.summaryWidth,
            height: summaryHeight
        )
        permissions = CGRect(
            x: 2 * room + Self.summaryContentWidth - permissionsMargins.sides,
            y: middle - cardsHeight / 2 - permissionsMargins.top,
            width: permissionsWidth,
            height: permissionsHeight
        )
        size = CGSize(width: page.width, height: height)
    }

    public static func permissionsWidth(onAPageOf width: CGFloat) -> CGFloat {
        let room = standSideBySide(onAPageOf: width) ? width - summaryContentWidth - permissionsMargins.sides : width
        return min(permissionsWidths.upperBound, room)
    }

    private static var summaryContentWidth: CGFloat {
        summaryWidth - 2 * summaryMargins.sides
    }

    private static func standSideBySide(onAPageOf width: CGFloat) -> Bool {
        width >= summaryContentWidth + permissionsWidths.lowerBound + permissionsMargins.sides
    }
}
