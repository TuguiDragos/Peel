import AppKit

/// Command-A outside a text field does what Edit > Select > Select All does on the page. macOS gives the key to its own
/// Select All, which selects the words of a field or the rows of a list and never the checkboxes of Peel's lists.
@MainActor
enum SelectAllKey {
    static func install() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard isCommandA(event), let menu = NSApp.mainMenu else { return event }
            return pressPagesSelectAll(firstResponder: NSApp.keyWindow?.firstResponder, in: menu) ? nil : event
        }
    }

    static func isCommandA(_ event: NSEvent) -> Bool {
        event.charactersIgnoringModifiers?.lowercased() == "a"
            && event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
    }

    /// Presses the page's Select All when nobody types in a text field and the page offers it, and answers whether it
    /// did. A text field keeps the key for its words.
    static func pressPagesSelectAll(firstResponder: NSResponder?, in menu: NSMenu) -> Bool {
        guard !(firstResponder is NSText), let item = pagesSelectAll(in: menu), let owner = item.menu else {
            return false
        }
        owner.update()
        guard item.isEnabled else { return false }
        owner.performActionForItem(at: owner.index(of: item))
        return true
    }

    /// The page's Select All: in Edit > Select, the item right before Deselect All (`SelectCommands.items`).
    static func pagesSelectAll(in menu: NSMenu) -> NSMenuItem? {
        let title = String(localized: "Select")
        for top in menu.items {
            guard let select = top.submenu?.items.first(where: { $0.title == title })?.submenu,
                  select.items.count >= 2
            else { continue }
            return select.items[select.items.count - 2]
        }
        return nil
    }
}
