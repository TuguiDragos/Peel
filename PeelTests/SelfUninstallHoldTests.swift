import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Synchronization
import Testing

@MainActor
struct SelfUninstallHoldTests {
    private func hold(
        everyMove: TrashFailure.Reason? = nil, block: SelfRemoval.Block? = nil,
        helper: PrivilegedHelper.Status? = .enabled, isAdministrator: Bool = true, isChangingTheHelper: Bool = false,
        way: SelfUninstall.Way? = .removePeel, appsAreRead: Bool = true
    ) -> SelfUninstall.Hold? {
        SelfUninstall.hold(
            everyMove: everyMove, block: block, helper: helper, isAdministrator: isAdministrator,
            isChangingTheHelper: isChangingTheHelper, way: way, appsAreRead: appsAreRead
        )
    }

    @Test func removePeelWaitsForEachThingItsRemovalNeeds() {
        #expect(hold() == nil)
        #expect(hold(everyMove: .historyUnreadable) == .everyMove(.historyUnreadable))
        #expect(hold(block: .excluded) == .block(.excluded))
        #expect(hold(helper: nil) == .helperNotKnown)
        #expect(hold(isChangingTheHelper: true) == .helperChanging)
        #expect(hold(isAdministrator: false) == .helperGoesFirst)
        #expect(hold(helper: .notRegistered, isAdministrator: false) == nil)
        #expect(hold(way: nil) == .notLookedYet)
        #expect(hold(way: .notKnown(.diskDidNotAnswer)) == .homebrewNotKnown(.diskDidNotAnswer))
        #expect(hold(appsAreRead: false) == .appsNotRead)
    }

    @Test func whatNothingElseCanEndIsSaidFirst() {
        let all = hold(
            everyMove: .historyUnreadable, block: .excluded, helper: nil, way: .notKnown(.unreadable),
            appsAreRead: false
        )
        #expect(all == .everyMove(.historyUnreadable))
        #expect(hold(block: .excluded, helper: nil, appsAreRead: false) == .block(.excluded))
        #expect(hold(isAdministrator: false, isChangingTheHelper: true) == .helperChanging)
    }

    @Test func aRemovalHeldSinceItsQuestionTakesNoStepAndSaysWhy() async {
        let told = Mutex<[SelfUninstall.Report]>([])
        let selfUninstall = SelfUninstall { report, _ in told.withLock { $0.append(report) } }
        let quitGuard = QuitGuard(asksToStop: { false }, answer: { _ in })
        let ran = Mutex(false)

        await selfUninstall.runAlone(heldBy: "Reading your apps…", quitGuard: quitGuard) { ran.withLock { $0 = true } }

        #expect(told.withLock { $0 } == [.stayed("Reading your apps…")])
        #expect(!ran.withLock { $0 })
    }

    @Test func anExcludedPeelDimsTheButtonAndIsSaidUnderItBeforeAnyQuestion() async throws {
        let pane = try MadeUpGeneralPane()
        defer { pane.forget() }
        let size = CGSize(width: 640, height: 2400)
        let excluded = SelfUninstall.explanation(of: .excluded, isAdministrator: true, helperIsRegistered: false)
        #expect(!VoiceOverHears(in: pane.view, size: size).values.contains(excluded))

        await pane.selfUninstall.lookAhead(exclusions: Exclusions(paths: [Bundle.main.bundleURL]))
        let heard = VoiceOverHears(in: pane.view, size: size)
        #expect(heard.values.contains(excluded))
        #expect(heard.dimmedButtons.contains(String(localized: "Remove Peel")))
        #expect(!heard.dimmedButtons.contains(String(localized: "Choose Tools…")))

        await pane.selfUninstall.lookAhead(exclusions: .none)
        #expect(!VoiceOverHears(in: pane.view, size: size).values.contains(excluded))
    }
}
