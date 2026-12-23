import AppKit
@testable import Peel
import SwiftUI
import Testing

/// The window has a split view for a whole page and another for a tool, so SwiftUI makes the sidebar again as one takes
/// the place of the other.
@MainActor
struct SidebarAppearanceTests {
    @Observable
    final class Shown {
        var isWholePage = true
    }

    private struct Columns: View {
        let shown: Shown
        let sidebar: AnyView

        var body: some View {
            if shown.isWholePage {
                NavigationSplitView { sidebar } detail: { Color.clear }
            } else {
                NavigationSplitView { sidebar } content: { Color.clear } detail: { Color.clear }
            }
        }
    }

    /// In a window out of sight macOS keeps a list at the root of the column vibrant for good.
    @Test func aSidebarMadeAgainIsNotDrawnVibrant() async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        let shown = Shown()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_307, height: 756), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Columns(shown: shown, sidebar: AnyView(madeUp.sidebar())))
        defer { window.contentView = nil }

        var last: NSOutlineView?
        for isWholePage in [true, false, true] {
            shown.isWholePage = isWholePage
            try await until("the sidebar is made", pause: .milliseconds(1)) {
                window.layoutIfNeeded()
                return window.views(NSOutlineView.self).first.map { $0 !== last } ?? false
            }
            last = window.views(NSOutlineView.self).first
            let scrolls = try #require(last?.enclosingScrollView)
            #expect(!scrolls.effectiveAppearance.allowsVibrancy, "a whole page: \(isWholePage)")
        }
    }
}
