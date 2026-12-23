import AppKit
import Observation
@testable import Peel
import SwiftUI
import Testing

struct MotionTests {
    @Test func aNumberFadesToItsNewValueUnderReduceMotion() {
        #expect(NumberTransition.transition(to: 12, reducingMotion: true) == .opacity)
        #expect(NumberTransition.transition(to: 12, reducingMotion: false) == .numericText(value: 12))
    }

    @MainActor @Observable
    final class Page {
        var figure = 1
        var answers = 0
        /// The animation of the last change of the figure.
        @ObservationIgnored var animation: Animation?
    }

    private struct Figure: View {
        let page: Page

        var body: some View {
            Text(verbatim: "\(page.figure)")
                .transaction { page.animation = $0.animation }
                .motion(value: page.figure)
                .showsAtOnce(page.answers)
                .motion(value: page.figure)
        }
    }

    @MainActor @Test func whatAnAnswerBringsShowsAtOnceWhereAnotherChangeIsAnimated() {
        let page = Page()
        let host = NSHostingView(rootView: Figure(page: page))
        host.layoutSubtreeIfNeeded()

        page.figure = 2
        host.layoutSubtreeIfNeeded()
        #expect(page.animation != nil)

        page.figure = 3
        page.answers = 1
        host.layoutSubtreeIfNeeded()
        #expect(page.animation == nil)
    }
}
