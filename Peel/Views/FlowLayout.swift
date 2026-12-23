import SwiftUI

/// Lays its views out in a line and starts another line when the next one would not fit, as text wraps its
/// words. For the badges and buttons under a title: in one `HStack`, a translated badge would break in two
/// inside its capsule and a button's title would be cut.
struct FlowLayout: Layout {
    var alignment = VerticalAlignment.center
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 6
    /// Each line reaches half of it above and below the middle its views are lined up on, even where none is that tall.
    var leastLineHeight: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, in: proposal.width ?? .infinity, height: proposal.height).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let arrangement = arrange(subviews, in: bounds.width, height: proposal.height)
        for (subview, frame) in zip(subviews, arrangement.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    /// Each view at its own width, or the whole width when it is wider than that, within the height proposed as
    /// `NoticeLayout` measures, and each line's views lined up on `alignment`: by default on the middle of each view's
    /// frame, or on the middle it names with `VerticalAlignment.center`, as words do with `middleOfCapitals(in:)`.
    private func arrange(
        _ subviews: Subviews, in width: CGFloat, height: CGFloat?
    ) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var guides: [CGFloat] = []
        var lineStart = 0
        let reach = leastLineHeight / 2
        var x: CGFloat = 0, y: CGFloat = 0, above = reach, below = reach, widest: CGFloat = 0

        func closeLine() {
            let line = lineStart..<frames.count
            let words = line.lazy.compactMap { index in
                subviews[index][MiddleOfWords.self].map { (top: y + above - guides[index], middle: $0) }
            }.first
            for index in line {
                let top = y + above - guides[index]
                frames[index].origin.y = words.map { $0.top + $0.middle.onPixels(top - $0.top) } ?? top
            }
            lineStart = frames.count
        }

        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width {
                size = subview.sizeThatFits(ProposedViewSize(width: width, height: height))
            }
            if x > 0, x + size.width > width {
                closeLine()
                y += above + below + lineSpacing
                x = 0
                (above, below) = (reach, reach)
            }
            let guide = subview.dimensions(in: ProposedViewSize(size))[alignment]
            frames.append(CGRect(x: x, y: y, width: size.width, height: size.height))
            guides.append(guide)
            widest = max(widest, x + size.width)
            x += size.width + spacing
            above = max(above, guide)
            below = max(below, size.height - guide)
        }
        closeLine()
        return (frames, CGSize(width: widest, height: frames.isEmpty ? 0 : y + above + below))
    }
}
