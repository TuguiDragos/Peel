import AppKit
@testable import Peel
import Testing

struct DockPresenceTests {
    @Test func leavesTheDockOnlyWhenAskedWhileInTheMenuBarWithNoWindowOpen() {
        #expect(!inTheDock(hidesFromDock: true, showsInMenuBar: true, hasAWindowOpen: false))
        #expect(inTheDock(hidesFromDock: true, showsInMenuBar: true, hasAWindowOpen: true))
        #expect(inTheDock(hidesFromDock: true, showsInMenuBar: false, hasAWindowOpen: false))
        #expect(inTheDock(hidesFromDock: false, showsInMenuBar: true, hasAWindowOpen: false))
    }

    @Test func staysInTheDockWhileHidden() {
        #expect(inTheDock(hidesFromDock: true, showsInMenuBar: true, hasAWindowOpen: false, isHidden: true))
    }

    @Test func keepsRunningWithNoWindowWhileInTheMenuBarOrWatchingTheTrashFromTheDock() {
        #expect(DockPresence.keepsRunningWithoutAWindow(showsInMenuBar: true, watchesTrash: false))
        #expect(DockPresence.keepsRunningWithoutAWindow(showsInMenuBar: false, watchesTrash: true))
        #expect(!DockPresence.keepsRunningWithoutAWindow(showsInMenuBar: false, watchesTrash: false))
        #expect(inTheDock(hidesFromDock: true, showsInMenuBar: false, hasAWindowOpen: false))
    }

    @Test func countsAMinimizedWindowButNeitherOneClosingNorOneThatCantBeMain() {
        let open = window(visible: true)
        #expect([open].containsAnOpenWindow())
        #expect([window(minimized: true)].containsAnOpenWindow())
        #expect(![open, window(visible: true, mayBeMain: false), window()].containsAnOpenWindow(besides: open))
    }

    private func inTheDock(
        hidesFromDock: Bool, showsInMenuBar: Bool, hasAWindowOpen: Bool, isHidden: Bool = false
    ) -> Bool {
        DockPresence.belongsInTheDock(
            hidesFromDock: hidesFromDock, showsInMenuBar: showsInMenuBar, hasAWindowOpen: hasAWindowOpen,
            isHidden: isHidden
        )
    }

    private func window(visible: Bool = false, minimized: Bool = false, mayBeMain: Bool = true) -> NSWindow {
        let window = StandInWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
        window.onScreen = visible
        window.minimized = minimized
        window.mayBeMain = mayBeMain
        return window
    }
}

/// Never ordered in, so the window server makes no window for it. Like AppKit's, it can become main only on screen.
private final class StandInWindow: NSWindow {
    var onScreen = false
    var minimized = false
    var mayBeMain = true

    override var isVisible: Bool { onScreen }
    override var isMiniaturized: Bool { minimized }
    override var canBecomeMain: Bool { mayBeMain && onScreen }
}
