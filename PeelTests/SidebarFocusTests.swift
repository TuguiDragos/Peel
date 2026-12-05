import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct SidebarFocusTests {
    private final class WatchedWindow: NSWindow {
        var windowsOfTheViewsGivenFocus: [NSWindow?] = []

        override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
            if let view = responder as? NSOutlineView { windowsOfTheViewsGivenFocus.append(view.window) }
            return super.makeFirstResponder(responder)
        }
    }

    private struct Sidebar: View {
        var body: some View {
            List {
                Text("A row")
                Text("Another row")
            }
            .takesFocusWhenNothingHasIt()
        }
    }

    private struct Rows: View {
        var body: some View {
            List {
                Text("A row")
                Text("Another row")
            }
        }
    }

    /// A window of three columns, the sidebar first, and the list in each.
    private func threeColumns() throws -> (window: NSWindow, lists: [NSOutlineView]) {
        let controller = NSSplitViewController()
        let sidebar = NSHostingController(rootView: Sidebar())
        controller.addSplitViewItem(NSSplitViewItem(sidebarWithViewController: sidebar))
        controller.addSplitViewItem(NSSplitViewItem(viewController: NSHostingController(rootView: Rows())))
        controller.addSplitViewItem(NSSplitViewItem(viewController: NSHostingController(rootView: Rows())))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 400),
            styleMask: [.titled], backing: .buffered, defer: true
        )
        window.contentViewController = controller
        window.setContentSize(NSSize(width: 900, height: 400))
        window.layoutIfNeeded()
        let lists = try controller.splitViewItems.map { try #require($0.viewController.view.firstList()) }
        return (window, lists)
    }

    /// As an app's page after an uninstall started from the keyboard: the focus goes to the Applications list.
    @Test func aPageThatGoesAwayWithTheFocusGivesItToTheListBesideIt() throws {
        let (window, lists) = try threeColumns()
        #expect(window.makeFirstResponder(lists[2]))

        lists[2].enclosingScrollView?.removeFromSuperview()

        #expect(window.firstResponder === lists[1])
    }

    @Test func aListThatGoesAwayWithTheFocusGivesItToTheSidebar() throws {
        let (window, lists) = try threeColumns()
        #expect(window.makeFirstResponder(lists[1]))

        lists[1].enclosingScrollView?.removeFromSuperview()

        #expect(window.firstResponder === lists[0])
    }

    @Test func aListIsGivenTheFocusOnlyOnceItIsInTheWindow() throws {
        let sidebar = NSHostingController(rootView: Sidebar())
        sidebar.view.frame = NSRect(x: 0, y: 0, width: 300, height: 300)
        sidebar.view.layoutSubtreeIfNeeded()
        let controller = NSSplitViewController()
        controller.addSplitViewItem(NSSplitViewItem(sidebarWithViewController: sidebar))
        controller.addSplitViewItem(NSSplitViewItem(viewController: NSHostingController(rootView: Color.clear)))
        controller.view.frame = NSRect(x: 0, y: 0, width: 800, height: 300)
        controller.view.layoutSubtreeIfNeeded()
        let window = WatchedWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 300),
            styleMask: [.titled], backing: .buffered, defer: true
        )

        window.contentViewController = controller
        window.setContentSize(NSSize(width: 900, height: 400))
        window.layoutIfNeeded()

        #expect(!window.windowsOfTheViewsGivenFocus.isEmpty)
        #expect(window.windowsOfTheViewsGivenFocus.allSatisfy { $0 === window })
        #expect(window.firstResponder is NSOutlineView)
    }
}
