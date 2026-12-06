import SwiftUI

/// The smallest control size the HIG gives for the Mac, 20 by 20 points.
enum MinimumTarget {
    static let side: CGFloat = 20

    /// How much a view of `size` lacks of that size each way, for a control that keeps its own size in the layout, such
    /// as a symbol in the place of a checkbox.
    static func missing(from size: CGSize) -> CGSize {
        CGSize(width: max(0, side - size.width), height: max(0, side - size.height))
    }
}

extension View {
    /// Makes the view at least 20 by 20 points, the smallest control size the HIG gives for the Mac, and makes
    /// that whole area clickable. Use it on a button whose label draws smaller, such as a borderless button's text.
    func minimumTarget() -> some View {
        centeredOnPixels(minWidth: MinimumTarget.side, minHeight: MinimumTarget.side)
            .contentShape(.rect)
    }
}
