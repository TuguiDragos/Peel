import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct TrailingRoomFieldTests {
    @Test func theTextStopsShortOfTheRoomLeftAtTheFieldsEnd() throws {
        let bounds = NSRect(x: 0, y: 0, width: 160, height: 22)
        let field = TrailingRoomField.Field(frame: bounds)
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        let cell = try #require(field.cell)
        let whole = cell.drawingRect(forBounds: bounds).width

        field.room = 18

        #expect(cell.drawingRect(forBounds: bounds).width == whole - 18)
    }

    @Test func aFieldBeingEditedGivesUpTheKeyboardWhenItsWindowCloses() {
        let window = KeyboardWatchingWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 60), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        let field = FieldBeingEdited(frame: NSRect(x: 20, y: 20, width: 160, height: 22))
        window.contentView?.addSubview(field)

        window.close()

        #expect(window.keyboardGivenUp == 1)
    }

    @Test func escapePutsBackWhatTheFieldIsToShow() {
        var asked = 0
        let coordinator = TrailingRoomField.Coordinator(
            text: .constant("Captura 2"), onSubmit: {}, onEndEditing: {}, onCancel: {
                asked += 1
                return "Captura"
            }
        )
        var shown: String?

        #expect(coordinator.handle(#selector(NSResponder.cancelOperation(_:))) { shown = $0 })
        #expect(asked == 1)
        #expect(shown == "Captura")
        #expect(!coordinator.handle(#selector(NSResponder.insertTab(_:))) { shown = $0 })
        #expect(asked == 1)
    }
}

private final class FieldBeingEdited: TrailingRoomField.Field {
    override var isBeingEdited: Bool {
        true
    }
}

private final class KeyboardWatchingWindow: NSWindow {
    var keyboardGivenUp = 0

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        if responder == nil {
            keyboardGivenUp += 1
        }
        return super.makeFirstResponder(responder)
    }
}
