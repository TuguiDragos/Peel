@testable import Peel
import SwiftUI
import Testing

@MainActor
struct HelpWhereCutTests {
    @Test func aLineHasATooltipOnlyWhereItIsCut() {
        let line = Text(verbatim: "/Library/Caches/org.example.tide").lineLimit(1)
        let words = Text(verbatim: "Everything it says")
        let wide = CGSize(width: 400, height: 80), narrow = CGSize(width: 60, height: 80)
        #expect(VoiceOverHears(in: line.help(words), size: wide).hints == ["Everything it says"])
        #expect(VoiceOverHears(in: line.helpWhereCut(words), size: wide).hints.isEmpty)
        #expect(VoiceOverHears(in: line.helpWhereCut(words), size: narrow).hints == ["Everything it says"])
    }

    @Test func aTooltipNeverChangesHowALineIsLaidOut() throws {
        let line = Text(verbatim: "/Library/Caches/org.example.tide").lineLimit(1).truncationMode(.middle)
        for width in [60.0, 400] {
            let without = try Rendered(inAWindowOf: beside(line), width: width)
            let with = try Rendered(inAWindowOf: beside(line.helpWhereCut(Text(verbatim: "Words"))), width: width)
            #expect(with.looksLike(without))
        }
    }

    private func beside(_ line: some View) -> some View {
        HStack(alignment: .firstTextBaseline) {
            line
            Text(verbatim: "42")
        }
    }
}
