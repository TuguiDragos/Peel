import Foundation
@testable import Peel
import Testing

@MainActor
struct SelectMenuItemsTests {
    /// Edit > Select is never empty, and its items are off while the page has no rows to select or a sheet is in
    /// front, since macOS 27 does not turn the menu itself off.
    @Test func editSelectKeepsItsItemsAndTurnsThemOff() {
        let commands = SelectCommands(
            part: MenuCommand(title: "Select Recommended", isEnabled: true) {},
            all: MenuCommand(title: "Select All", isEnabled: true) {},
            none: MenuCommand(title: "Deselect All", isEnabled: false) {}
        )
        let shown = { (commands: SelectCommands?, isOff: Bool) in
            SelectCommands.items(commands, isOff: isOff).map { (String(localized: $0.title), $0.isEnabled) }
        }

        #expect(shown(nil, false).map(\.0) == [String(localized: "Select All"), String(localized: "Deselect All")])
        #expect(shown(nil, false).allSatisfy { !$0.1 })
        #expect(shown(commands, false).map(\.1) == [true, true, false])
        #expect(shown(commands, true).allSatisfy { !$0.1 })
    }

    /// Forget Receipt and Forget All sit in the headings of lists, where Tab never goes, so the File menu offers them.
    @Test func theFileMenuShowsWhatAPageOffersAndTurnsItOff() {
        let receipt = MenuCommand(title: "Forget Receipt…", isEnabled: true) {}
        let all = MenuCommand(title: "Forget All Receipts with Nothing Left…", isEnabled: false) {}
        let shown = { (isOff: Bool) in
            MenuCommand.shown([receipt, nil, all], isOff: isOff).map { (String(localized: $0.title), $0.isEnabled) }
        }

        #expect(shown(false).map(\.0) == [String(localized: receipt.title), String(localized: all.title)])
        #expect(shown(false).map(\.1) == [true, false])
        #expect(shown(true).allSatisfy { !$0.1 })
    }
}
