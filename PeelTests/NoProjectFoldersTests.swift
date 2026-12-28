import AppKit
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
struct NoProjectFoldersTests {
    @Test func itsButtonsFitTheListColumn() {
        let suggested = ["Developer", "Projects", "Code", "src"].map { URL(filePath: "/Users/Shared/\($0)") }
        let host = NSHostingController(rootView: NoProjectFolders(suggested: suggested, choose: {}, add: { _ in }))
        let column = ListColumn.width

        let size = host.sizeThatFits(in: CGSize(width: column, height: 2_000))

        #expect(size.width <= column)
    }

    /// A window is at least as tall as its columns ask, and SwiftUI asks a column as if it had no width, where a text
    /// takes a line for every letter.
    @Test(.untilItIsAHang) func itNeverMakesTheWindowTaller() async throws {
        let madeUp = try await MadeUpPages()
        let settings = try MadeUpDefaults()
        defer {
            madeUp.forget()
            settings.forget()
        }
        let list = madeUp.inPeel(ProjectList().environment(ProjectLibrary(defaults: settings.defaults)))

        let least = NSHostingController(rootView: list).sizeThatFits(in: .zero)

        #expect(least.height <= WindowFloor.preferred.height)
    }

    @Test func manyUsualPlacesScrollUnderTheMainButton() async throws {
        let suggested = (1...50).map { URL(filePath: "/Users/Shared/Place \($0)") }
        let column = CGSize(width: ListColumn.width, height: 700)
        let host = NSHostingView(
            rootView: NoProjectFolders(suggested: suggested, choose: {}, add: { _ in })
                .frame(width: column.width, height: column.height)
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: column), styleMask: [.titled], backing: .buffered, defer: true
        )
        window.contentView = host

        try await until("the usual places are laid out in a scroll view", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return !Self.scrolling(in: host).isEmpty
        }

        let scrolling = Self.scrolling(in: host)
        for view in scrolling {
            let frame = view.convert(view.bounds, to: host)
            let fromTop = host.isFlipped ? frame.minY : host.bounds.height - frame.maxY
            #expect(host.bounds.contains(frame))
            #expect(fromTop >= column.height / 4)
        }
    }

    private static func scrolling(in view: NSView) -> [NSScrollView] {
        let own = (view as? NSScrollView).flatMap { scroll in
            (scroll.documentView?.frame.height ?? 0) > scroll.contentView.bounds.height + 1 ? [scroll] : nil
        } ?? []
        return own + view.subviews.flatMap(scrolling)
    }
}
