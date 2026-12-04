import SwiftUI

extension VerticalAlignment {
    nonisolated static let middleOfTheLines = VerticalAlignment(MiddleOfTheLines.self)

    /// What an `HStack` aligns on to keep a control at its end whole pixels from its lines' first baseline, as
    /// `MarksAfterLines` does, while the stack gives out the room: a switch takes less than it asks for there.
    nonisolated static let middleOnPixels = VerticalAlignment(MiddleOnPixels.self)

    private nonisolated enum MiddleOfTheLines: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
            dimensions.height / 2
        }
    }

    private nonisolated enum MiddleOnPixels: AlignmentID {
        static func defaultValue(in dimensions: ViewDimensions) -> CGFloat {
            dimensions.height / 2
        }
    }
}

extension View {
    /// Names, for `middleOnPixels`, the middle of these lines whole pixels from their first baseline.
    func linesMiddleOnPixels(_ scale: CGFloat) -> some View {
        alignmentGuide(.middleOnPixels) { lines in
            lines[.firstTextBaseline] - (lines[.firstTextBaseline] - lines.height / 2).onPixels(of: scale)
        }
    }

    /// Names, for `middleOnPixels`, the middle of a control beside lines whole pixels from its top.
    func markMiddleOnPixels(_ scale: CGFloat) -> some View {
        alignmentGuide(.middleOnPixels) { mark in (mark.height / 2).onPixels(of: scale) }
    }
}

/// One mark before lines of words or any number after them, each on the lines' `middle` with its top whole pixels from
/// their `baseline`, since SwiftUI draws the words and each mark from the pixel nearest its place.
struct MarksBesideLines: Layout {
    enum Side {
        case before, after
    }

    let side: Side
    let spacing: CGFloat
    let scale: CGFloat
    var baseline = VerticalAlignment.firstTextBaseline
    var middle = VerticalAlignment.middleOfTheLines

    /// What each size offered came to, so a row is worked out once for it however often SwiftUI asks: a row asks its
    /// lines for their guides each time, and so does every row around it.
    struct Cache {
        fileprivate var parts: [Offer: Parts?] = [:]
    }

    fileprivate struct Offer: Hashable {
        var width: CGFloat?
        var height: CGFloat?
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    fileprivate struct Parts {
        var lines: ViewDimensions
        var linesProposal: ProposedViewSize
        var linesTop: CGFloat
        var marks: [(dimensions: ViewDimensions, top: CGFloat)]
        var marksWidth: CGFloat
        var height: CGFloat
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        guard let parts = parts(of: subviews, width: proposal.width, height: proposal.height, cache: &cache) else {
            return subviews.first?.sizeThatFits(proposal) ?? .zero
        }
        return CGSize(width: parts.lines.width + parts.marksWidth, height: parts.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard case let (marks, lines)? = split(subviews),
              let parts = parts(of: subviews, width: bounds.width, height: proposal.height, cache: &cache) else {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
            return
        }
        let top = bounds.midY - parts.height / 2
        lines.place(at: CGPoint(x: linesX(in: bounds, parts), y: top + parts.linesTop), proposal: parts.linesProposal)
        var x = side == .before ? bounds.minX : bounds.minX + parts.lines.width + spacing
        for (mark, place) in zip(marks, parts.marks) {
            mark.place(at: CGPoint(x: x, y: top + place.top), proposal: .unspecified)
            x += place.dimensions.width + spacing
        }
    }

    /// The lines' own guides, as if the marks were not there, else one only a mark names, such as a size's baseline.
    func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) -> CGFloat? {
        guard let parts = parts(of: subviews, width: bounds.width, height: proposal.height, cache: &cache) else {
            return subviews.first?.dimensions(in: ProposedViewSize(bounds.size))[explicit: guide].map {
                bounds.minY + $0
            }
        }
        let top = bounds.midY - parts.height / 2
        if let value = parts.lines[explicit: guide] {
            return top + parts.linesTop + value
        }
        for mark in parts.marks {
            if let value = mark.dimensions[explicit: guide] {
                return top + mark.top + value
            }
        }
        return nil
    }

    /// The lines' own guides, so a list row's line starts where it would without the marks.
    func explicitAlignment(
        of guide: HorizontalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Cache
    ) -> CGFloat? {
        guard let parts = parts(of: subviews, width: bounds.width, height: proposal.height, cache: &cache) else {
            return subviews.first?.dimensions(in: ProposedViewSize(bounds.size))[explicit: guide].map {
                bounds.minX + $0
            }
        }
        return parts.lines[explicit: guide].map { linesX(in: bounds, parts) + $0 }
    }

    private func linesX(in bounds: CGRect, _ parts: Parts) -> CGFloat {
        side == .before ? bounds.minX + parts.marksWidth : bounds.minX
    }

    private func split(_ subviews: Subviews) -> (marks: [LayoutSubview], lines: LayoutSubview)? {
        switch side {
        case .before: subviews.count == 2 ? ([subviews[0]], subviews[1]) : nil
        case .after: subviews.count > 1 ? (Array(subviews.dropFirst()), subviews[0]) : nil
        }
    }

    private func parts(of subviews: Subviews, width: CGFloat?, height: CGFloat?, cache: inout Cache) -> Parts? {
        let offer = Offer(width: width, height: height)
        if let known = cache.parts[offer] { return known }
        // A window being resized offers a new width with every frame.
        if cache.parts.count >= 8 { cache.parts.removeAll(keepingCapacity: true) }
        let made = made(of: subviews, width: width, height: height)
        cache.parts[offer] = made
        return made
    }

    private func made(of subviews: Subviews, width: CGFloat?, height: CGFloat?) -> Parts? {
        guard case let (markViews, linesView)? = split(subviews) else { return nil }
        let marks = markViews.map { $0.dimensions(in: .unspecified) }
        let marksWidth = marks.reduce(0) { $0 + $1.width + spacing }
        let linesProposal = ProposedViewSize(width: width.map { max($0 - marksWidth, 0) }, height: height)
        let lines = linesView.dimensions(in: linesProposal)
        let onTheBaseline = lines[baseline]
        let tops = marks.map { onTheBaseline - (onTheBaseline - lines[middle] + $0.height / 2).onPixels(of: scale) }
        // A mark taller than the lines reaches above them, and the lines then move down by as much.
        let top = min(0, tops.min() ?? 0)
        let bottom = zip(marks, tops).reduce(lines.height) { max($0, $1.1 + $1.0.height) }
        return Parts(
            lines: lines, linesProposal: linesProposal, linesTop: -top,
            marks: zip(marks, tops).map { (dimensions: $0, top: $1 - top) }, marksWidth: marksWidth,
            height: bottom - top
        )
    }
}

struct MarkBeforeLines<Mark: View, Lines: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder let mark: Mark
    @ViewBuilder let lines: Lines
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        MarksBesideLines(side: .before, spacing: spacing, scale: displayScale) {
            mark
            lines
        }
    }
}

struct MarksAfterLines<Lines: View, Marks: View>: View {
    let spacing: CGFloat
    @ViewBuilder let lines: Lines
    @ViewBuilder let marks: Marks
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        MarksBesideLines(side: .after, spacing: spacing, scale: displayScale) {
            lines
            marks
        }
    }
}
