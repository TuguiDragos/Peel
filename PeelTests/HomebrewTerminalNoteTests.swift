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

    @Test func theOutputSaysWhatToDoWhenSudoStoppedTheCommand() {
        let note = { (output: String, isAdministrator: Bool) in
            HomebrewOutputView.sudoNote(on: output, isAdministrator: isAdministrator)?.key
        }
        let noTerminal = "sudo: a terminal is required to read the password"
        let unavailable = "sudo is unavailable or disabled by HOMEBREW_NO_SUDO."

        #expect(note(noTerminal, true) == "If the command needs your password, run it in Terminal.")
        #expect(note(noTerminal, false) == HomebrewDetailView.sudoRefusesThisAccount.key)
        #expect(note(unavailable, false) == HomebrewDetailView.sudoRefusesThisAccount.key)
        #expect(note(unavailable, true) == nil)
        #expect(note("Error: Download failed", false) == nil)
    }

    @Test func anUpdatesRowSaysItNeedsTerminalOnlyWhenTheNoteAboveDoesNot() {
        let sudo = HomebrewPackage(name: "battery", kind: .cask, upgradeNeedsAnAdministrator: true)
        let plain = HomebrewPackage(name: "wget", kind: .formula)

        let byHand = HomebrewPackage(name: "byhand", kind: .cask, isInstalledByHand: true)

        #expect(HomebrewList.saysItNeedsTerminal(sudo, everyChangeGoesThere: false))
        #expect(HomebrewList.saysItNeedsTerminal(byHand, everyChangeGoesThere: false))
        #expect(HomebrewDetailView.copyUpgrade(of: byHand).key == "Copy Reinstall Command")
        #expect(HomebrewDetailView.copyUpgrade(of: sudo).key == "Copy Upgrade Command")
        #expect(!HomebrewList.saysItNeedsTerminal(plain, everyChangeGoesThere: false))
        #expect(!HomebrewList.saysItNeedsTerminal(sudo, everyChangeGoesThere: true))
        #expect(!HomebrewList.saysItNeedsTerminal(plain, everyChangeGoesThere: true))
    }
}
