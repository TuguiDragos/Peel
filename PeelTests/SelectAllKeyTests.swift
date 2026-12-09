import AppKit
@testable import Peel
import Testing

@MainActor
struct SelectAllKeyTests {
    final class Presses: NSObject {
        var macOSs = 0
        var pages = 0
        @objc func selectText(_ sender: Any?) { macOSs += 1 }
        @objc func selectRows(_ sender: Any?) { pages += 1 }
    }

    /// An Edit menu laid out as Peel's: macOS's Select All, then the Select menu of the page.
    private func menu(
        _ presses: Presses, pageItems: [String] = ["Select Recommended", "Select All…", "Deselect All"]
    ) -> NSMenu {
        let edit = NSMenu(title: "Edit")
        let macOSs = edit.addItem(withTitle: "Select All", action: #selector(Presses.selectText(_:)), keyEquivalent: "a")
        macOSs.target = presses
        edit.addItem(.separator())
        let select = NSMenu(title: String(localized: "Select"))
        for title in pageItems {
            let item = select.addItem(withTitle: title, action: #selector(Presses.selectRows(_:)), keyEquivalent: "")
            item.target = presses
        }
        edit.addItem(withTitle: String(localized: "Select"), action: nil, keyEquivalent: "").submenu = select
        let main = NSMenu(title: "Main")
        main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        return main
    }

    @Test func findsThePagesSelectAllRightBeforeDeselectAll() {
        let presses = Presses()
        #expect(SelectAllKey.pagesSelectAll(in: menu(presses))?.title == "Select All…")
        #expect(SelectAllKey.pagesSelectAll(in: menu(presses, pageItems: ["Select All", "Deselect All"]))?.title == "Select All")
    }

    @Test func givesTheKeyToThePageUnlessTextIsBeingTyped() {
        let presses = Presses()
        let main = menu(presses)

        #expect(SelectAllKey.pressPagesSelectAll(firstResponder: nil, in: main))
        #expect(SelectAllKey.pressPagesSelectAll(firstResponder: NSButton(), in: main))
        #expect(!SelectAllKey.pressPagesSelectAll(firstResponder: NSTextView(), in: main), "a text field keeps its words")
        #expect(presses.pages == 2)
        #expect(presses.macOSs == 0)
    }

    @Test func leavesTheKeyAloneWhileThePageOffersNoSelectAll() {
        let presses = Presses()
        let main = menu(presses)
        let item = SelectAllKey.pagesSelectAll(in: main)
        item?.menu?.autoenablesItems = false
        item?.isEnabled = false

        #expect(!SelectAllKey.pressPagesSelectAll(firstResponder: nil, in: main))
        #expect(presses.pages == 0)
    }

    @Test func answersOnlyCommandA() throws {
        func key(_ characters: String, _ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0
            ))
        }
        #expect(SelectAllKey.isCommandA(try key("a", .command)))
        #expect(!SelectAllKey.isCommandA(try key("a", [.command, .shift])))
        #expect(!SelectAllKey.isCommandA(try key("a", [])))
        #expect(!SelectAllKey.isCommandA(try key("c", .command)))
    }
}
