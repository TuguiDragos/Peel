import AppKit

/// Command-A outside a text field is the page's Select All while the page offers its Select commands, even with that
/// Select All off; otherwise it stays the Select All of macOS, which selects the words of a field.
@MainActor
enum SelectAllKey {
    /// AppKit leaves the monitor to whoever asked for it. This one watches for as long as Peel runs.
    private static var monitor: Any?

    static func install() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard isCommandA(event), let menu = NSApp.mainMenu else { return event }
            return pressPagesSelectAll(firstResponder: NSApp.keyWindow?.firstResponder, in: menu) ? nil : event
        }
    }

    /// Caps Lock changes nothing, and the letter is also read as typed with Command held: a Cyrillic, Greek, Hebrew,
    /// Arabic, or Thai layout gives another letter for that key alone.
    static func isCommandA(_ event: NSEvent) -> Bool {
        event.modifierFlags.intersection([.shift, .control, .option, .command]) == .command
            && [event.characters, event.charactersIgnoringModifiers].contains { $0?.lowercased() == "a" }
    }

    /// Answers whether the page takes the key, which it does while nobody types in a text field and any of its Select
    /// commands is on, and presses Select All only while that one is on.
    static func pressPagesSelectAll(firstResponder: NSResponder?, in menu: NSMenu) -> Bool {
        guard !(firstResponder is NSText) else { return false }
        // SwiftUI fills a menu of the menu bar only when AppKit asks its delegate, as before it matches a shortcut.
        for top in menu.items {
            if let submenu = top.submenu { submenu.delegate?.menuNeedsUpdate?(submenu) }
        }
        guard let item = pagesSelectAll(in: menu), let owner = item.menu else { return false }
        owner.update()
        guard owner.items.contains(where: \.isEnabled) else { return false }
        if item.isEnabled {
            owner.performActionForItem(at: owner.index(of: item))
        }
        return true
    }

    /// The page's Select All, once Edit > Select is up to date: the item before Deselect All (`SelectCommands.items`).
    static func pagesSelectAll(in menu: NSMenu) -> NSMenuItem? {
        let title = String(localized: "Select")
        for top in menu.items {
            guard let select = top.submenu?.items.first(where: { $0.title == title })?.submenu else { continue }
            select.delegate?.menuNeedsUpdate?(select)
            guard select.items.count >= 2 else { continue }
            return select.items[select.items.count - 2]
        }
        return nil
    }
}
