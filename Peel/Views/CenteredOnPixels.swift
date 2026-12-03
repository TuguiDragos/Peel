import SwiftUI

extension View {
    /// Centers this view in a frame at least this big, as `frame(minWidth:minHeight:)` does but at its own height and
    /// with its top whole pixels below the frame's, since SwiftUI draws each from the pixel nearest its place.
    func centeredOnPixels(minWidth: CGFloat = 0, minHeight: CGFloat = 0) -> some View {
        modifier(CenteredOnPixels(minWidth: minWidth, minHeight: minHeight))
    }
}

private struct CenteredOnPixels: ViewModifier {
    @Environment(\.displayScale) private var displayScale
    let minWidth: CGFloat
    let minHeight: CGFloat

    func body(content: Content) -> some View {
        OnPixels(minWidth: minWidth, minHeight: minHeight, scale: displayScale) {
            content
        }
    }
}

private struct OnPixels: Layout {
    let minWidth: CGFloat
    let minHeight: CGFloat
    let scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.reduce(CGSize(width: minWidth, height: minHeight)) { size, subview in
            let own = subview.sizeThatFits(offer(proposal))
            return CGSize(
                width: max(size.width, min(own.width, proposal.width ?? own.width)),
                height: max(size.height, own.height)
            )
        }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let own = subview.sizeThatFits(offer(proposal))
            subview.place(
                at: CGPoint(x: bounds.midX, y: top(of: own.height, in: bounds)), anchor: .top, proposal: offer(proposal)
            )
        }
    }

    func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        guard let own = subviews.first?.dimensions(in: offer(proposal)) else { return nil }
        return own[explicit: guide].map { top(of: own.height, in: bounds) + $0 }
    }

    func explicitAlignment(
        of guide: HorizontalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        guard let own = subviews.first?.dimensions(in: offer(proposal)) else { return nil }
        return own[explicit: guide].map { bounds.midX - own.width / 2 + $0 }
    }

    private func offer(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: proposal.width.map { max($0, minWidth) }, height: nil)
    }

    private func top(of height: CGFloat, in bounds: CGRect) -> CGFloat {
        bounds.minY + ((bounds.height - height) / 2).onPixels(of: scale)
    }
}
