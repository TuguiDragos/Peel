import Foundation
@testable import PeelCore
import Testing

@MainActor
struct RemovalQuestionTests {
    private let first = RemovalRequest(urls: [URL(filePath: "/Users/me/Library/Caches/a")], sizes: [:])

    /// The question asks about the selection as it was when it appeared, and the move takes exactly that.
    @Test func startsTheRemovalItAskedAbout() {
        let question = RemovalQuestion()
        question.ask(first)

        #expect(question.isAsking)
        #expect(question.start() == first)
    }

    /// The question stands for what it showed: a selection that changes under it closes it, and one that stays
    /// the same leaves it up.
    @Test func closesWhenTheSelectionChangesUnderIt() {
        let question = RemovalQuestion()
        question.ask(first)

        question.selectionChanged(to: first.urls)
        #expect(question.isAsking)
        question.selectionChanged(to: [])
        #expect(!question.isAsking)
    }

    /// A second confirmation while a removal runs starts nothing, and the removal counts as running until it ends.
    @Test func runsOneRemovalAtATime() {
        let question = RemovalQuestion()
        question.ask(first)

        #expect(question.start() == first)
        #expect(question.isRemoving)
        #expect(question.start() == nil)
        question.finish()
        #expect(!question.isRemoving)
    }

    /// A scan the page asks for while the question is up waits, and runs once the question is closed.
    @Test func aScanAskedForWhileTheQuestionIsUpWaitsUntilItCloses() {
        let question = RemovalQuestion()
        question.ask(first)

        #expect(!question.mayScan())
        #expect(!question.hasWaitingScan)
        question.isAsking = false
        #expect(question.hasWaitingScan)
        #expect(question.mayScan())
        #expect(!question.hasWaitingScan)
    }

    /// A scan asked for during a removal waits too, and the scan that ends the removal covers it.
    @Test func aScanAskedForDuringARemovalIsCoveredByTheScanThatEndsIt() {
        let question = RemovalQuestion()
        question.ask(first)
        _ = question.start()
        question.isAsking = false

        #expect(!question.mayScan())
        #expect(!question.hasWaitingScan)
        question.selectionChanged(to: [])
        #expect(question.isRemoving)
        question.finish()
        #expect(!question.hasWaitingScan)
        #expect(question.mayScan())
    }

    @Test func whatTheOptionsSayGoesWithTheRemoval() {
        let question = RemovalQuestion()
        question.ask(first)
        #expect(question.start() == first, "both start selected")
        question.finish()

        question.resetsPrivacy = false
        question.ask(first)
        let request = question.start()
        #expect(request?.resetsPrivacy == false && request?.removesFromTheDock == true)
    }

    @Test func aQuestionWithoutOptionsDoesWhatBothWould() {
        let question = RemovalQuestion()
        question.ask(first)
        question.resetsPrivacy = false
        question.removesFromTheDock = false
        question.isAsking = false

        question.ask(first, offeringOptions: false)
        #expect(!question.offersOptions)
        #expect(question.start() == first)
    }

    @Test(arguments: [(true, false), (true, true), (false, true), (false, false)])
    func aPressAsksOrOnlyWarnsOrMovesAtOnce(asks: Bool, warns: Bool) {
        let question = RemovalQuestion()
        func goesOn() -> Bool {
            question.goOn(with: first, asking: UninstallQuestions(beforeMoving: asks), warns: warns, pressedAt: 0)
        }
        #expect(!goesOn() && !question.isAsking && !question.isRemoving, "its page is not on screen")

        question.isOnScreen = true
        #expect(goesOn() == (!asks && !warns) && question.isRemoving == (!asks && !warns))
        #expect(question.isAsking == (asks || warns) && question.offersOptions == (asks || !warns))
        #expect(question.request == first)
    }

    @Test func nothingStartsWhileHomebrewUpgradesTheApp() {
        let question = RemovalQuestion()
        question.isOnScreen = true
        func goesOn(asking asks: Bool) -> Bool {
            question.goOn(
                with: first, asking: UninstallQuestions(beforeMoving: asks), warns: false, pressedAt: question.started
            )
        }
        question.ask(first)
        question.waitsForHomebrew = true
        #expect(!question.isAsking, "it asked about the version that is leaving")
        #expect(question.start() == nil)
        #expect(!goesOn(asking: true) && !goesOn(asking: false) && !question.isAsking && !question.isRemoving)

        question.waitsForHomebrew = false
        #expect(goesOn(asking: false))
        question.waitsForHomebrew = true
        #expect(question.isRemoving, "a removal already under way goes on")
    }

    @Test func aRemovalNobodyIsAskedAboutRunsAlone() {
        let question = RemovalQuestion()
        question.isOnScreen = true
        func starts(_ request: RemovalRequest, pressedAt started: Int) -> Bool {
            question.goOn(
                with: request, asking: UninstallQuestions(beforeMoving: false), warns: false, pressedAt: started
            )
        }
        question.ask(first)
        #expect(!starts(first, pressedAt: question.started), "a question is up")
        question.isAsking = false

        let pressed = question.started
        #expect(!starts(RemovalRequest(urls: [], sizes: [:]), pressedAt: pressed), "nothing is selected")
        #expect(starts(first, pressedAt: pressed))
        #expect(question.isRemoving && question.request == first && !question.mayScan())
        #expect(!starts(first, pressedAt: pressed), "one runs")
        question.finish()
        #expect(!starts(first, pressedAt: pressed), "pressed before the one that has ended")
        #expect(starts(first, pressedAt: question.started))
    }

    @Test func totalsWhatWasMeasuredAndSaysWhenSomethingWasNot() {
        let measured = URL(filePath: "/Users/me/Library/Caches/measured")
        let unknown = URL(filePath: "/Users/me/Library/Caches/unknown")

        #expect(
            RemovalRequest(urls: [measured], sizes: [measured: 100]).total == SizeTotal(known: 100, isComplete: true)
        )
        #expect(
            RemovalRequest(urls: [measured, unknown], sizes: [measured: 100]).total
                == SizeTotal(known: 100, isComplete: false)
        )
        let inside = measured.appending(path: "inside")
        #expect(
            RemovalRequest(urls: [measured, inside], sizes: [measured: 100, inside: 60]).total
                == SizeTotal(known: 100, isComplete: true),
            "an item inside another moves with it and frees nothing more"
        )
    }
}
