import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct LayoutLeastSizeTests {
    private func leastAndIdealHeight(of view: some View) -> (least: CGFloat, ideal: CGFloat) {
        let host = NSHostingController(rootView: view)
        return (host.sizeThatFits(in: .zero).height, host.view.fittingSize.height)
    }

    @Test func aNoticeAskedForItsLeastSizeIsNoTallerThanItsIdealOne() {
        let heights = leastAndIdealHeight(of: Notice(
            title: Text(verbatim: "History no longer lists 1 older removal"), detail: nil, kind: .note,
            step: "What was moved is still in the Trash unless you emptied it."
        ) { EmptyView() })

        #expect(heights.least <= heights.ideal)
    }

    @Test func aStepNoLinesOfTheRulesFitSaysItIsWiderThanItsRoom() {
        let step = StepText(words: AttributedString("Run " + String(repeating: "abcdefghij", count: 8) + " now.")).font(.caption)
        let host = NSHostingController(rootView: step)

        #expect(host.sizeThatFits(in: CGSize(width: 200, height: 1000)).width > 200)
        #expect(host.sizeThatFits(in: CGSize(width: 1000, height: 1000)).width < 1000)
    }

    @Test func aStepIsNeverShownInAFormThatFitsOnlyOnceCutShort() {
        let step = StepText(words: AttributedString(
            "First, second, and then a much longer last part of the sentence that runs well past the room."
        )).font(.caption)
        let host = NSHostingController(rootView: step)

        #expect(host.sizeThatFits(in: CGSize(width: 200, height: 1000)).width > 150)
        #expect(host.sizeThatFits(in: CGSize(width: 200, height: 27)).width > 150)
    }

    @Test func aFlowAskedForItsLeastSizeIsNoTallerThanItsIdealOne() {
        let heights = leastAndIdealHeight(of: FlowLayout {
            Text(verbatim: "Needs approval, or was turned off")
            Button("Open System Settings") {}
                .buttonStyle(.link)
        })

        #expect(heights.least <= heights.ideal)
    }
}
