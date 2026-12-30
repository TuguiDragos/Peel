import AppKit
import SwiftUI
import Testing

/// What VoiceOver hears in a view. SwiftUI makes the elements that say it only while something like VoiceOver listens.
@MainActor
struct VoiceOverHears {
    let values: [String]
    /// The words of a tooltip are heard as a hint.
    let hints: [String]
    let buttons: [String]
    /// What each element is called, or says, in the order they are read.
    let inOrder: [String]
    let dimmedButtons: [String]

    init(in view: some View, size: CGSize) {
        let stopListening = Self.listen()
        defer { stopListening() }
        let window = Self.window(showing: view, size: size)
        defer { window.contentView = nil }
        self.init(in: window)
    }

    /// What it hears now in a window that stays, made by `window(showing:size:)` after `listen()`.
    init(in window: NSWindow) {
        window.layoutIfNeeded()
        self.init(in: [window.contentView].compactMap(\.self))
    }

    /// What it hears in the rows of the list `view` shows, which are made only as the run loop turns.
    init(inTheRowsOf view: some View, size: CGSize) async throws {
        let stopListening = Self.listen()
        defer { stopListening() }
        let window = Self.window(showing: view, size: size)
        defer { window.contentView = nil }
        var rows: [NSView] = []
        try await until("the list has its rows", pause: .milliseconds(20)) {
            window.layoutIfNeeded()
            guard let list = window.views(NSTableView.self).first else { return false }
            rows = (0..<list.numberOfRows).compactMap { list.rowView(atRow: $0, makeIfNecessary: false) }
            return !rows.isEmpty && rows.count == list.numberOfRows
        }
        self.init(in: rows)
    }

    private static var listeners = 0 {
        didSet { NSApp.setValue(listeners > 0, forKey: "accessibilityEnhancedUserInterface") }
    }

    /// Has SwiftUI make what VoiceOver hears, until each test that listens has called what this returns.
    static func listen() -> () -> Void {
        listeners += 1
        return { listeners -= 1 }
    }

    static func window(showing view: some View, size: CGSize) -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(
            rootView: view.frame(width: size.width, height: size.height, alignment: .top)
        )
        return window
    }

    private init(in views: [NSView]) {
        let elements = views.flatMap(Self.elements)
        values = elements.compactMap { $0.value(forKey: "accessibilityValue") as? String }
        hints = elements.compactMap { $0.value(forKey: "accessibilityHelp") as? String }
        inOrder = elements.compactMap {
            [$0.value(forKey: "accessibilityLabel"), $0.value(forKey: "accessibilityValue")]
                .compactMap { $0 as? String }.first { !$0.isEmpty }
        }
        let found = elements.filter {
            $0.value(forKey: "accessibilityRole") as? String == NSAccessibility.Role.button.rawValue
        }
        buttons = found.compactMap { $0.value(forKey: "accessibilityLabel") as? String }
        dimmedButtons = found.filter { $0.value(forKey: "accessibilityEnabled") as? Bool == false }
            .compactMap { $0.value(forKey: "accessibilityLabel") as? String }
    }

    private static func elements(under element: NSObject) -> [NSObject] {
        // A table counts its columns among its children, and they are no elements.
        guard element.responds(to: #selector(NSView.accessibilityChildren)) else { return [] }
        let children = element.value(forKey: "accessibilityChildren") as? [NSObject] ?? []
        return [element] + children.flatMap(elements)
    }
}
