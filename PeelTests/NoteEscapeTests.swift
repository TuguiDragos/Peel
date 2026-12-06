import AppKit
@testable import Peel
import SwiftUI
import Testing

/// One at a time: an Escape sent to the app reaches the watch of every note.
@Suite(.serialized) @MainActor struct NoteEscapeTests {
    private static func key(_ characters: String, code: UInt16) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        ))
    }

    @Test func onlyEscapeClosesAnOpenNote() throws {
        #expect(NoteCard.isEscape(try Self.key("\u{1B}", code: 53)))
        #expect(!NoteCard.isEscape(try Self.key("a", code: 0)))
        #expect(!NoteCard.isEscape(try Self.key("\r", code: 36)))
    }

    @Test func escapeClosesANoteThatShows() throws {
        var closes = 0
        let watch = EscapeWatch { true }
        watch.close = { closes += 1 }
        watch.start()
        defer { watch.stop() }

        NSApp.sendEvent(try Self.key("a", code: 0))
        #expect(closes == 0)
        NSApp.sendEvent(try Self.key("\u{1B}", code: 53))
        #expect(closes == 1)
        #expect(watch.isWatching)
    }

    /// SwiftUI says nothing to a note that goes with the row it was opened from, as when a search hides that row.
    @Test func theWatchOfANoteThatLeftEndsAtTheNextEscape() throws {
        var closes = 0
        var isShown = true
        let watch = EscapeWatch { isShown }
        watch.close = { closes += 1 }
        watch.start()
        defer { watch.stop() }

        isShown = false
        NSApp.sendEvent(try Self.key("\u{1B}", code: 53))

        #expect(closes == 0)
        #expect(!watch.isWatching)
    }

    @Test func aNoteWatchesOnlyWhileItStandsInAWindow() async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        let host = NSHostingView(rootView: NoteCard(heading: Text(verbatim: "Left alone"), detail: nil))
        window.contentView = host
        var anchor: ClosesNoteAtEscape.Anchor?
        for _ in 0..<100 where anchor == nil {
            window.layoutIfNeeded()
            try? await Task.sleep(for: .milliseconds(5))
            anchor = Self.anchor(in: host)
        }
        let watch = try #require(anchor).watch

        #expect(watch.isWatching)
        window.contentView = nil
        #expect(!watch.isWatching)
    }

    private static func anchor(in view: NSView) -> ClosesNoteAtEscape.Anchor? {
        for subview in view.subviews {
            if let anchor = subview as? ClosesNoteAtEscape.Anchor { return anchor }
            if let found = anchor(in: subview) { return found }
        }
        return nil
    }
}
