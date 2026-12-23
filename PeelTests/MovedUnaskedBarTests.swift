import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct MovedUnaskedBarTests {
    @Test(arguments: [
        (["Tide"], 0, "Tide is in the Trash"),
        (["Tide"], 1, "Tide and its 1 file are in the Trash"),
        (["Tide [2](x) *new*"], 0, "Tide [2](x) *new* is in the Trash"),
        (["Tide [2](x) *new*"], 4, "Tide [2](x) *new* and its 4 files are in the Trash"),
        (["Ebb", "Tide"], 0, "2 apps are in the Trash"),
        (["Ebb", "Tide"], 1, "2 apps and their 1 file are in the Trash"),
        (["Ebb", "Reef", "Tide"], 12, "3 apps and their 12 files are in the Trash"),
    ])
    func namesOneAppAndCountsSeveralAndTheirFiles(apps: [String], files: Int, english: String) throws {
        func drawn(_ words: Text) throws -> Rendered {
            try Rendered(of: words.environment(\.locale, Locale(identifier: "en")))
        }
        let words = try drawn(MovedUnaskedBar.words(apps: apps, files: files))
        let areAsWritten = try words.looksLike(drawn(Text(verbatim: english)))
        #expect(areAsWritten)
    }

    @Test func aKeyHeldDownIsNoNewPress() throws {
        func delete(isARepeat: Bool) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", isARepeat: isARepeat, keyCode: 51
            ))
        }
        let click = try #require(NSEvent.mouseEvent(
            with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 0
        ))
        #expect(try delete(isARepeat: true).isRepeatedKey)
        #expect(try !delete(isARepeat: false).isRepeatedKey && !click.isRepeatedKey)
    }
}
