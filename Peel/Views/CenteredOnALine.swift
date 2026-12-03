import SwiftUI

extension View {
    func centeredOnALine(of font: Font? = nil, besideFigures: Bool = false) -> some View {
        modifier(CenteredOnALine(font: font, besideFigures: besideFigures))
    }
}

private struct CenteredOnALine: ViewModifier {
    @Environment(\.font) private var environmentFont
    @Environment(\.fontResolutionContext) private var fontContext
    @Environment(\.displayScale) private var displayScale
    let font: Font?
    let besideFigures: Bool

    func body(content: Content) -> some View {
        let words = WordsMiddle(of: font ?? environmentFont ?? .body, in: fontContext, onPixelsOf: displayScale)
        OnALine(words: words, besideFigures: besideFigures) {
            line
                .hidden()
                .frame(width: 0)
                .accessibilityHidden(true)
            content
        }
    }

    @ViewBuilder
    private var line: some View {
        let line = Text(verbatim: " ").checkboxTitleLine()
        if let font {
            line.font(font)
        } else {
            line
        }
    }
}

private struct OnALine: Layout {
    let words: WordsMiddle
    let besideFigures: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // Each part is measured at the size offered, as in a ZStack. At its own size the line could not change height,
        // and a stack of it and a second line would offer each half its height, shrinking a title that can shrink.
        subviews.reduce(.zero) { size, subview in
            let own = subview.sizeThatFits(proposal)
            return CGSize(width: max(size.width, own.width), height: max(size.height, own.height))
        }
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let line = subviews[0].dimensions(in: .unspecified)
        let baseline = bounds.midY - line.height / 2 + line[.firstTextBaseline]
        subviews[0].place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: .unspecified)
        let mark = subviews[1].dimensions(in: .unspecified).height
        let above = besideFigures ? words.onPixels(baseline - bounds.midY + mark / 2) : words.topOfAMark(mark)
        subviews[1].place(at: CGPoint(x: bounds.midX, y: baseline - above), anchor: .top, proposal: .unspecified)
    }

    func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        guard guide == .firstTextBaseline || guide == .lastTextBaseline || guide == .checkboxTitleLine,
              let first = subviews.first else { return nil }
        let line = first.dimensions(in: .unspecified)
        return bounds.midY - line.height / 2 + line[guide]
    }
}
