import SwiftUI

extension VerticalAlignment {
    nonisolated static let middleOfTheLines = VerticalAlignment(MiddleOfTheLines.self)

    private nonisolated enum MiddleOfTheLines: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
            dimensions.height / 2
        }
    }
}

/// A mark beside lines of words, on the lines' `middle` with its top whole pixels from their `baseline`, since
/// SwiftUI draws the words and the mark each from the pixel nearest its place.
struct MarkBesideLines: Layout {
    enum Side {
        case before, after
    }

    let side: Side
    let spacing: CGFloat
    let scale: CGFloat
    var baseline = VerticalAlignment.firstTextBaseline
    var middle = VerticalAlignment.middleOfTheLines

    private struct Parts {
        var lines: ViewDimensions
        var linesProposal: ProposedViewSize
        var markWidth: CGFloat
        var linesTop: CGFloat
        var markTop: CGFloat
        var height: CGFloat
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let parts = parts(of: subviews, width: proposal.width, height: proposal.height) else {
            return subviews.first?.sizeThatFits(proposal) ?? .zero
        }
        return CGSize(width: parts.markWidth + spacing + parts.lines.width, height: parts.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let parts = parts(of: subviews, width: bounds.width, height: proposal.height) else {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
            return
        }
        let top = bounds.midY - parts.height / 2
        let (mark, lines) = side == .before ? (subviews[0], subviews[1]) : (subviews[1], subviews[0])
        let linesX = side == .before ? bounds.minX + parts.markWidth + spacing : bounds.minX
        let markX = side == .before ? bounds.minX : bounds.minX + parts.lines.width + spacing
        lines.place(at: CGPoint(x: linesX, y: top + parts.linesTop), proposal: parts.linesProposal)
        mark.place(at: CGPoint(x: markX, y: top + parts.markTop), proposal: .unspecified)
    }

    /// The lines' own guides, as if the mark were not there.
    func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? {
        guard let parts = parts(of: subviews, width: bounds.width, height: proposal.height) else {
            return subviews.first?.dimensions(in: ProposedViewSize(bounds.size))[explicit: guide].map {
                bounds.minY + $0
            }
        }
        return parts.lines[explicit: guide].map { bounds.midY - parts.height / 2 + parts.linesTop + $0 }
    }

    private func parts(of subviews: Subviews, width: CGFloat?, height: CGFloat?) -> Parts? {
        guard subviews.count == 2 else { return nil }
        let (markView, linesView) = side == .before ? (subviews[0], subviews[1]) : (subviews[1], subviews[0])
        let mark = markView.dimensions(in: .unspecified)
        let linesProposal = ProposedViewSize(width: width.map { max($0 - mark.width - spacing, 0) }, height: height)
        let lines = linesView.dimensions(in: linesProposal)
        let onTheBaseline = lines[baseline]
        let markTop = onTheBaseline - (onTheBaseline - lines[middle] + mark.height / 2).onPixels(of: scale)
        // A mark taller than the lines reaches above them, and the lines then move down by as much.
        let top = min(0, markTop)
        return Parts(
            lines: lines, linesProposal: linesProposal, markWidth: mark.width, linesTop: -top,
            markTop: markTop - top, height: max(lines.height, markTop + mark.height) - top
        )
    }
}

struct SymbolBeforeLines<Symbol: View, Lines: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder let symbol: Symbol
    @ViewBuilder let lines: Lines
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        MarkBesideLines(side: .before, spacing: spacing, scale: displayScale) {
            symbol
            lines
        }
    }
}
