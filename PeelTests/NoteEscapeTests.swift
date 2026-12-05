import AppKit
@testable import Peel
import Testing

struct NoteEscapeTests {
    @Test func onlyEscapeClosesAnOpenNote() throws {
        func key(_ characters: String, code: UInt16) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
            ))
        }

        #expect(NoteCard.isEscape(try key("\u{1B}", code: 53)))
        #expect(!NoteCard.isEscape(try key("a", code: 0)))
        #expect(!NoteCard.isEscape(try key("\r", code: 36)))
    }
}
