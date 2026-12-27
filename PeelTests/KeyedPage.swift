import AppKit
@testable import Peel
import SwiftUI
import Testing

/// A page in a window out of sight, whose list has the keyboard focus and is sent real keys.
@MainActor
final class KeyedPage {
    enum Key: UInt16 {
        case space = 49, left = 123, right = 124, down = 125, up = 126

        var characters: String {
            switch self {
            case .space: " "
            case .left: "\u{F702}"
            case .right: "\u{F703}"
            case .down: "\u{F701}"
            case .up: "\u{F700}"
            }
        }
    }

    let window: NSWindow

    init(window: NSWindow) { self.window = window }

    convenience init(_ page: some View) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 706, height: 1_300), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: page.transaction { $0.disablesAnimations = true })
        self.init(window: window)
    }

    var table: NSTableView? { window.views(NSTableView.self).first }

    var chosen: [Int] { table.map { Array($0.selectedRowIndexes) } ?? [] }

    /// The checkboxes of the list, from the top.
    var checkboxes: [NSButton] {
        window.views(NativeCheckbox.Host.self).map(\.button).sorted {
            $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY
        }
    }

    var checked: [Int] { checkboxes.indices.filter { checkboxes[$0].state == .on } }

    func press(_ key: Key) {
        guard let table else { return }
        window.makeFirstResponder(table)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: key == .space ? [] : [.function, .numericPad],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: key.characters, charactersIgnoringModifiers: key.characters, isARepeat: false,
                keyCode: key.rawValue
            ) else { continue }
            window.sendEvent(event)
        }
    }

    /// What the list answers AppKit, which asks before a click chooses the row it lands on.
    var lightsAClickedRow: Bool {
        guard let outline = table as? NSOutlineView, let last = outline.item(atRow: outline.numberOfRows - 1) else {
            return false
        }
        return outline.delegate?.outlineView?(outline, shouldSelectItem: last) ?? true
    }

    func settle(_ what: Comment, _ condition: () -> Bool) async throws {
        try await until(what, pause: .milliseconds(20)) {
            window.layoutIfNeeded()
            return condition()
        }
    }

    func close() { window.contentView = nil }
}
