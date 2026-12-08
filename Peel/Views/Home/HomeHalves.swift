import PeelCore
import SwiftUI

struct HomeHalves: Layout {
    let page: CGSize
    /// The window's title bar above the page, so the halves stand on the middle of the whole window.
    var barHeight: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(of: subviews, on: CGSize(width: proposal.width ?? page.width, height: page.height)).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let arrangement = arrangement(of: subviews, on: bounds.size)
        let summary = arrangement.summary.offsetBy(dx: bounds.minX, dy: bounds.minY)
        let permissions = arrangement.permissions.offsetBy(dx: bounds.minX, dy: bounds.minY)
        subviews[0].place(
            at: CGPoint(x: summary.midX, y: summary.minY), anchor: .top, proposal: ProposedViewSize(summary.size)
        )
        subviews[1].place(at: permissions.origin, proposal: ProposedViewSize(permissions.size))
    }

    private func arrangement(of subviews: Subviews, on page: CGSize) -> HomeArrangement {
        let summary = ProposedViewSize(width: HomeArrangement.summaryWidth, height: nil)
        let permissions = ProposedViewSize(width: HomeArrangement.permissionsWidth(onAPageOf: page.width), height: nil)
        return HomeArrangement(
            page: page,
            barHeight: barHeight,
            summaryHeight: subviews[0].sizeThatFits(summary).height,
            permissionsHeight: subviews[1].sizeThatFits(permissions).height
        )
    }
}

extension EdgeInsets {
    init(_ margins: HomeArrangement.Margins) {
        self.init(top: margins.top, leading: margins.sides, bottom: margins.bottom, trailing: margins.sides)
    }
}
