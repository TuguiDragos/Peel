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
}
