import Accessibility
import AppKit
import SwiftUI

/// A button that says it worked. Copying to the pasteboard changes nothing on screen, so without an answer
/// the only way to know it took is to paste somewhere and look.
struct CopyButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Read when the button is clicked, so it copies what holds then.
    let text: () -> String
    var title: LocalizedStringResource = "Copy"
    /// Called once the pasteboard holds the text, for a page that says so itself: the button then keeps its title.
    private let whenCopied: (() -> Void)?
    /// Asked at the click, for a text that must still be true then.
    private let mayCopy: (() async -> Bool)?

    init(
        text: @autoclosure @escaping () -> String, title: LocalizedStringResource = "Copy",
        whenCopied: (() -> Void)? = nil, onlyIf mayCopy: (() async -> Bool)? = nil
    ) {
        self.text = text
        self.title = title
        self.whenCopied = whenCopied
        self.mayCopy = mayCopy
    }

    static let answerLasts = Duration.seconds(1.6)

    @State private var isAsking = false
    /// Counted, so a second click while "Copied" shows starts its time again.
    @State private var copies = 0

    private var hasCopied: Bool { copies > 0 }
    private var showsCopied: Bool { hasCopied && whenCopied == nil }

    var body: some View {
        Button {
            guard let mayCopy else { return copy() }
            let copiedBefore = NSPasteboard.general.changeCount
            isAsking = true
            Task {
                let isAllowed = await mayCopy()
                isAsking = false
                // What the person copied elsewhere meanwhile stays.
                if isAllowed, NSPasteboard.general.changeCount == copiedBefore { copy() }
            }
        } label: {
            Label {
                // Both words are laid out and one is drawn, so the button keeps its width.
                ZStack(alignment: .leading) {
                    Text(title)
                        .opacity(showsCopied ? 0 : 1)
                        .accessibilityHidden(showsCopied)
                    Text("Copied")
                        .opacity(showsCopied ? 1 : 0)
                        .accessibilityHidden(!showsCopied)
                }
            } icon: {
                Image(systemName: showsCopied ? "checkmark" : "doc.on.doc")
            }
            .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
        }
        .disabled(isAsking)
        .motion(.step, value: showsCopied)
        // Tied to the state rather than to a timer, so leaving the page cancels it and coming back is clean.
        .task(id: copies) {
            guard hasCopied else { return }
            try? await Task.sleep(for: Self.answerLasts)
            guard !Task.isCancelled else { return }
            copies = 0
        }
    }

    private func copy() {
        // The button exists to say the copy took, so it says so only when the pasteboard agrees.
        NSPasteboard.general.clearContents()
        copies = NSPasteboard.general.setString(text(), forType: .string) ? copies + 1 : 0
        // VoiceOver does not read a title that changes under its cursor, so the copy is announced as well.
        if hasCopied {
            AccessibilityNotification.Announcement(AttributedString(localized: "Copied")).post()
            whenCopied?()
        }
    }
}
