import SwiftUI

/// Lays its views out in a line and starts another line when the next one would not fit, as text wraps its
/// words. For the badges and buttons under a title: in one `HStack`, a translated badge would break in two
/// inside its capsule and a button's title would be cut.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 6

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
    /// `NoticeLayout` measures, and each line's views centered on one another: on the middle of each view's frame, or
    /// on the middle it names with `VerticalAlignment.center`, as words do with `centeredOnLowercaseLetters(of:)`.
    private func arrange(
        _ subviews: Subviews, in width: CGFloat, height: CGFloat?
    ) -> (frames: [CGRect], size: CGSize) {
        var frames: [CGRect] = []
        var middles: [CGFloat] = []
        var lineStart = 0
        var x: CGFloat = 0, y: CGFloat = 0, above: CGFloat = 0, below: CGFloat = 0, widest: CGFloat = 0

        func closeLine() {
            for index in lineStart..<frames.count {
                frames[index].origin.y = y + above - middles[index]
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
                (above, below) = (0, 0)
            }
            let middle = subview.dimensions(in: ProposedViewSize(size))[VerticalAlignment.center]
            frames.append(CGRect(x: x, y: y, width: size.width, height: size.height))
            middles.append(middle)
            widest = max(widest, x + size.width)
            x += size.width + spacing
            above = max(above, middle)
            below = max(below, size.height - middle)
        }
        closeLine()
        return (frames, CGSize(width: widest, height: frames.isEmpty ? 0 : y + above + below))
    }
}

extension View {
    /// Names the middle of the lowercase letters of the view's first line in `font` as its middle, so a `FlowLayout`
    /// sets the badges beside these words where the eye puts the middle of words of mostly lowercase letters: the
    /// middle of their frame reads high.
    func centeredOnLowercaseLetters(of font: Font) -> some View {
        modifier(LowercaseMiddle(font: font))
    }
}

private struct LowercaseMiddle: ViewModifier {
    @Environment(\.fontResolutionContext) private var fontContext
    let font: Font

    func body(content: Content) -> some View {
        let middle = CTFontGetXHeight(font.resolve(in: fontContext).ctFont) / 2
        content.alignmentGuide(VerticalAlignment.center) { $0[.firstTextBaseline] - middle }
    }
}
