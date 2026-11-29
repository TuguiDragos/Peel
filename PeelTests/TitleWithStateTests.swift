@testable import Peel
import SwiftUI
import Testing

@MainActor
struct TitleWithStateTests {
    @Test func theCircledIStandsBeforeTheTitleAndTheStateRightAfterIt() throws {
        let title = TitleWithState(note: InfoNote(name: "zsh-autosuggestions", detail: Text(verbatim: "Suggests."))) {
            Text(verbatim: "zsh-autosuggestions")
                .font(.body.weight(.semibold))
        } state: {
            StatePill(title: "Installed", symbol: "checkmark.circle", tint: .green)
        }
        let runs = Ink.runs(of: title, width: 600)

        try #require(runs.count >= 3, "\(runs)")
        #expect(runs[0].width < 20, "the first thing drawn is \(runs[0])")
        #expect(runs[2].minX - runs[1].maxX < 20, "the state stands \(runs[2].minX - runs[1].maxX) points from the title")
    }

    @Test func theCircledIStandsAsCloseBeforeATitleAsAfterOne() throws {
        let before = Ink.runs(of: TitleWithState(note: InfoNote(name: "Status", detail: nil)) {
            Text(verbatim: "Status")
        } state: {
            EmptyView()
        }, width: 300)
        let after = Ink.runs(of: titled("Status", "What it is."), width: 300)
        try #require(before.count == 2 && after.count == 2, "\(before) \(after)")
        let gapBefore = before[1].minX - before[0].maxX
        let gapAfter = after[1].minX - after[0].maxX

        #expect(abs(gapBefore - gapAfter) <= 1, "\(gapBefore) points before the title, \(gapAfter) after one")
    }
}
