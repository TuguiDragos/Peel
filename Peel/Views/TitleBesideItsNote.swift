import SwiftUI

struct TitleBesideItsNote<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        TitleBesideItsNoteLayout {
            content.minimumScaleFactor(TitleBesideItsNoteLayout.smallestScale)
        }
    }
}

private struct TitleBesideItsNoteLayout: Layout {
    static let smallestScale = 0.9
    let spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(of: subviews, width: proposal.width).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let arrangement = arrangement(of: subviews, width: bounds.width)
        for (subview, frame) in zip(subviews, arrangement.frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrangement(of subviews: Subviews, width: CGFloat?) -> (frames: [CGRect], size: CGSize) {
        guard subviews.count == 2 else {
            let size = subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)) ?? .zero
            return (subviews.map { _ in CGRect(origin: .zero, size: size) }, size)
        }
        let title = subviews[0]
        let note = subviews[1]
        let whole = title.sizeThatFits(.unspecified)
        let noteSize = note.sizeThatFits(.unspecified)
        let room = (width ?? .infinity) - spacing - noteSize.width
        if whole.width * Self.smallestScale <= room {
            let titleSize = whole.width <= room
                ? whole : title.sizeThatFits(ProposedViewSize(width: room, height: whole.height))
            let titleBaseline = title.dimensions(in: ProposedViewSize(titleSize))[.firstTextBaseline]
            let noteBaseline = note.dimensions(in: .unspecified)[.firstTextBaseline]
            let top = max(titleBaseline, noteBaseline)
            let titleFrame = CGRect(origin: CGPoint(x: 0, y: top - titleBaseline), size: titleSize)
            let noteFrame = CGRect(origin: CGPoint(x: titleSize.width + spacing, y: top - noteBaseline), size: noteSize)
            let size = CGSize(width: noteFrame.maxX, height: max(titleFrame.maxY, noteFrame.maxY))
            return ([titleFrame, noteFrame], size)
        }
        let titleSize = title.sizeThatFits(ProposedViewSize(width: width, height: nil))
        let fullWidth = max(titleSize.width, noteSize.width)
        let titleFrame = CGRect(origin: CGPoint(x: (fullWidth - titleSize.width) / 2, y: 0), size: titleSize)
        let noteFrame = CGRect(
            origin: CGPoint(x: (fullWidth - noteSize.width) / 2, y: titleSize.height + spacing), size: noteSize
        )
        return ([titleFrame, noteFrame], CGSize(width: fullWidth, height: noteFrame.maxY))
    }
}
