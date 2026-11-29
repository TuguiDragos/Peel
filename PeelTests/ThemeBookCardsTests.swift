import AppKit
@testable import Peel
import PeelCore
import Testing

@MainActor
struct ThemeBookCardsTests {
    @Test func withKeyboardNavigationOnTheFocusRingGoesAroundTheMiddleCard() {
        let cards = ThemeBookCardsView(themes: TerminalThemeCatalog.all, start: 0)
        cards.frame = NSRect(x: 0, y: 0, width: 900, height: 300)
        cards.page = 400
        cards.isKeyboardNavigationOn = { true }

        let ring = cards.focusRingMaskBounds

        #expect(ring.width == 400)
        #expect(ring.height > 200 && ring.height < 300)
        #expect(ring.midX == 450 && ring.midY == 150)
    }

    @Test func withKeyboardNavigationOffTheCardsShowNoFocusRing() {
        let cards = ThemeBookCardsView(themes: TerminalThemeCatalog.all, start: 0)
        cards.frame = NSRect(x: 0, y: 0, width: 900, height: 300)
        cards.page = 400
        cards.isKeyboardNavigationOn = { false }

        #expect(cards.focusRingMaskBounds == .zero)
    }

    @Test func tabStopsAtTheCardsOnlyWhileKeyboardNavigationIsOnAndAClickAlwaysGivesThemTheKeyboard() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        let cards = ThemeBookCardsView(themes: TerminalThemeCatalog.all, start: 0)
        window.contentView = cards

        cards.isKeyboardNavigationOn = { true }
        #expect(cards.canBecomeKeyView)
        cards.isKeyboardNavigationOn = { false }
        #expect(!cards.canBecomeKeyView)
        #expect(cards.acceptsFirstResponder)
    }
}
