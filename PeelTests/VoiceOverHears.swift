import AppKit
import SwiftUI

/// What VoiceOver hears in a view. SwiftUI makes the elements that say it only while something like VoiceOver listens.
@MainActor
struct VoiceOverHears {
    let values: [String]
    /// The words of a tooltip are heard as a hint.
    let hints: [String]

    init(in view: some View, size: CGSize) {
        let listening = "accessibilityEnhancedUserInterface"
        let before = NSApp.value(forKey: listening)
        NSApp.setValue(true, forKey: listening)
        defer { NSApp.setValue(before, forKey: listening) }
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height, alignment: .top))
        window.contentView = host
        defer { window.contentView = nil }
        window.layoutIfNeeded()
        let elements = Self.elements(under: host)
        values = elements.compactMap { $0.value(forKey: "accessibilityValue") as? String }
        hints = elements.compactMap { $0.value(forKey: "accessibilityHelp") as? String }
    }

    private static func elements(under element: NSObject) -> [NSObject] {
        let children = element.value(forKey: "accessibilityChildren") as? [NSObject] ?? []
        return [element] + children.flatMap(elements)
    }
}
