import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct HomebrewTerminalNoteTests {
    @Test func saysWhoRunsASudoCommandOnAnAccountThatIsNotAnAdministrators() {
        #expect(HomebrewDetailView.needsTerminal(isAdministrator: true).count == 1)
        let said = HomebrewDetailView.needsTerminal(isAdministrator: false)
        #expect(said.count == 2)
        #expect(said.last?.key.contains("is not an administrator") == true)
    }

    @Test func anUpdatesRowSaysItNeedsTerminalOnlyWhenTheNoteAboveDoesNot() {
        let sudo = HomebrewPackage(name: "battery", kind: .cask, upgradeNeedsAnAdministrator: true)
        let plain = HomebrewPackage(name: "wget", kind: .formula)

        #expect(HomebrewList.saysItNeedsTerminal(sudo, everyChangeGoesThere: false))
        #expect(!HomebrewList.saysItNeedsTerminal(plain, everyChangeGoesThere: false))
        #expect(!HomebrewList.saysItNeedsTerminal(sudo, everyChangeGoesThere: true))
        #expect(!HomebrewList.saysItNeedsTerminal(plain, everyChangeGoesThere: true))
    }
}
