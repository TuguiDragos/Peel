import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct SelectMenuItemsTests {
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

    private final class Chosen: RowSelection {
        var selectedURLs: Set<URL> = []
        func select(_ selection: Set<URL>) { selectedURLs = selection }
    }

    @Test func selectAllAsksUnlessThePersonTurnedItsQuestionOff() {
        let recommended = URL(filePath: "/Users/me/Library/Caches/a"), other = URL(filePath: "/Users/me/Library/b")
        let list = SelectableRows(
            rows: [recommended, other], selectable: [recommended, other], recommended: [recommended]
        )
        let chosen = Chosen()
        var asked: [Int] = []

        let asking = SelectCommands(for: list, in: chosen, asksFirst: true) { asked.append($0) }
        #expect(asking.all.title.key == "Select All…")
        asking.all.perform()
        #expect(asked == [1] && chosen.selectedURLs.isEmpty)

        let atOnce = SelectCommands(for: list, in: chosen, asksFirst: false) { asked.append($0) }
        #expect(atOnce.all.title.key == "Select All")
        atOnce.all.perform()
        #expect(asked == [1] && chosen.selectedURLs == [recommended, other])
    }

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
