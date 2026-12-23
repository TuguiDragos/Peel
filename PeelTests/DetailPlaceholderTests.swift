@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
struct DetailPlaceholderTests {
    @Test func theNameStandsStillWhenWhatTheToolHoldsComes() throws {
        func firstInkedLine(saying summary: AttributedString?) throws -> Int {
            let pane = DetailPlaceholder(
                tool: .developer, summary: summary, wait: LongWait(), instruction: "Choose a tool or an app to see its caches."
            )
            let drawn = try Rendered(inAWindowOf: pane.frame(height: 400), width: 600)
            return try #require(
                (0..<drawn.lines).first { y in (0..<drawn.columns).contains { drawn.gray($0, y) < 200 } }
            )
        }

        let waiting = try firstInkedLine(saying: nil)
        #expect(try firstInkedLine(saying: AttributedString("25 tools and apps.")) == waiting)
        #expect(try firstInkedLine(saying: AttributedString("25 tools and apps.\n3 updates waiting.")) == waiting)
    }
}
