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

    /// Fills a menu only when asked, as SwiftUI fills a menu of the menu bar.
    final class FillsWhenAsked: NSObject, NSMenuDelegate {
        let presses: Presses
        init(_ presses: Presses) { self.presses = presses }
        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            for title in ["Select All", "Deselect All"] {
                let item = menu.addItem(withTitle: title, action: #selector(Presses.selectRows(_:)), keyEquivalent: "")
                item.target = presses
            }
        }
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

    @Test func keepsTheKeyWhileThePageOffersItsCommandsWithSelectAllOff() {
        let presses = Presses()
        let main = menu(presses)
        let all = SelectAllKey.pagesSelectAll(in: main)
        all?.menu?.autoenablesItems = false
        all?.isEnabled = false

        #expect(SelectAllKey.pressPagesSelectAll(firstResponder: nil, in: main), "everything is selected already")
        #expect(presses.pages == 0)

        all?.menu?.items.forEach { $0.isEnabled = false }
        #expect(!SelectAllKey.pressPagesSelectAll(firstResponder: nil, in: main), "under a sheet, or with no page")
        #expect(presses.pages == 0)
        #expect(presses.macOSs == 0)
    }

    @Test func asksTheMenuToBeUpToDateBeforeReadingIt() throws {
        let presses = Presses()
        let main = menu(presses, pageItems: [])
        let filler = FillsWhenAsked(presses)
        let select = try #require(main.items.first?.submenu?.items.last?.submenu)
        select.delegate = filler

        #expect(SelectAllKey.pressPagesSelectAll(firstResponder: nil, in: main))
        #expect(presses.pages == 1)
    }

    @Test func swiftUIsOwnMenusAreAskedWithoutFault() throws {
        let main = try #require(NSApp.mainMenu)
        #expect(main.items.contains { $0.submenu?.delegate != nil })
        #expect(!SelectAllKey.pressPagesSelectAll(firstResponder: nil, in: main), "the test host shows no page")
    }

    @Test func answersOnlyCommandA() throws {
        func key(_ characters: String, alone: String? = nil, _ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: alone ?? characters, isARepeat: false, keyCode: 0
            ))
        }
        #expect(SelectAllKey.isCommandA(try key("a", .command)))
        #expect(SelectAllKey.isCommandA(try key("a", alone: "\u{0444}", .command)), "the key of a Russian layout")
        #expect(SelectAllKey.isCommandA(try key("A", [.command, .capsLock])))
        #expect(!SelectAllKey.isCommandA(try key("c", alone: "\u{0441}", .command)))
        #expect(!SelectAllKey.isCommandA(try key("a", [.command, .shift])))
        #expect(!SelectAllKey.isCommandA(try key("a", [])))
        #expect(!SelectAllKey.isCommandA(try key("c", .command)))
    }
}
