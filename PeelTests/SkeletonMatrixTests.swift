import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

/// Every page with a skeleton, as its own view shows it over made-up results: once its scan answers, each row stands on
/// the pixels where the skeleton had one, whatever the width, the screen, the scroll bars and the text.
@MainActor
@Suite(.holdsTheSkeletonShapes)
struct SkeletonMatrixTests {
    enum Page: String, CaseIterable {
        case applications, backgroundItems, developer, extensions, fileSearch, history, homebrew, installers, intel
        case orphans, packages, plugins, projects, space, spaceArea, cloud, appPage, severalApps, reset

        /// A page whose header stays through its scan, over the rows its skeleton stands for.
        var keepsItsHeader: Bool { [.spaceArea, .cloud, .appPage, .severalApps, .reset].contains(self) }
        /// The list beside the sidebar and without it, a page from the least the window gives it, and the sheet. In
        /// English the titles of Installers take a second line only in a narrower list.
        var widths: [Double] {
            switch self {
            case .reset: [560, 560]
            case .installers: [366, 590, 240]
            case _ where keepsItsHeader: [480, 706, 1_100]
            default: [366, 590]
            }
        }
    }

    struct Look {
        let width: Double
        let scale: Double
        let scrollBars: NSScroller.Style
        var isBold = false
        /// Whether the window was made for another width and another screen, and took its own while the skeleton stood.
        var isChanged = false

        /// Tall enough for every row, unless a scroll bar says how long the list is.
        var height: Double { scrollBars == .legacy ? 704 : 3_000 }

        /// macOS 26 takes a scroll bar out again where the setting of the Mac shows none at rest.
        private static var permanent: NSScroller.Style {
            if #available(macOS 27, *) { .legacy } else { NSScroller.preferredScrollerStyle }
        }

        /// Two looks at each width, each look at one width or more.
        static func all(widths: [Double]) -> [Look] {
            widths.enumerated().flatMap { index, width in
                index % 2 == 0
                    ? [
                        Look(width: width, scale: 1, scrollBars: permanent),
                        Look(width: width, scale: 2, scrollBars: .overlay, isBold: true, isChanged: true),
                    ]
                    : [
                        Look(width: width, scale: 2, scrollBars: permanent, isBold: true),
                        Look(width: width, scale: 1, scrollBars: permanent, isChanged: true),
                    ]
            }
        }

        var name: String {
            "\(Int(width)) wide at \(Int(scale))x, \(scrollBars == .legacy ? "scroll bars" : "no scroll bars")\(isBold ? ", bold" : "")\(isChanged ? ", changed" : "")"
        }
    }

    @Test(.untilItIsAHang, arguments: Page.allCases)
    func eachRowOfAPageStandsWhereItsSkeletonHadOne(page: Page) async throws {
        let made = try await MadeUpPages()
        defer { made.forget() }
        await made.fillHistory()
        try made.fillTheHome()
        // The page is shown once with what it finds, so its skeleton knows its shape.
        let taught = try Shown(page, Look(width: page.widths[0], scale: 2, scrollBars: .overlay), of: made)
        taught.answer()
        let found = try await holds(within: waitLimit, pause: .milliseconds(10)) {
            taught.showsWhatItFound && taught.holdsStill
        }
        try #require(found, "\(page) does not list what it found: \(taught.holds)")
        taught.close()

        let shown = try Look.all(widths: page.widths).map { try Shown(page, $0, of: made) }
        let stand = try await holds(within: waitLimit, pause: .milliseconds(10)) {
            shown.allSatisfy { $0.showsItsSkeleton && $0.holdsStill }
        }
        try #require(stand, "no skeleton of \(page): \(shown.map(\.holds))")
        for one in shown where one.look.isChanged { one.takeItsLook() }
        try await until("the skeletons of \(page) follow their windows", pause: .milliseconds(10)) {
            shown.allSatisfy(\.holdsStill)
        }
        let skeletons = try shown.map {
            try (rows: $0.rows(), foot: $0.roomAtTheFoot, scrollBar: $0.scrollBar(), made: $0.rowsMade)
        }
        for one in shown { one.answer() }
        try await until("\(page) lists what it found", pause: .milliseconds(10)) {
            shown.allSatisfy { $0.showsWhatItFound && $0.holdsStill }
        }

        for (one, skeleton) in zip(shown, skeletons) {
            let found = try one.rows()
            #expect(
                found.count == skeleton.rows.count,
                "\(page), \(one.look.name): \(skeleton.rows.count) rows then \(found.count)"
            )
            // The skeleton of a page that keeps its header begins with a row of its own, in place of the header.
            let off = zip(skeleton.rows, found).enumerated().dropFirst(page.keepsItsHeader ? 1 : 0)
                .filter { $0.element.0 != $0.element.1 }
            #expect(
                off.isEmpty,
                "\(page), \(one.look.name): row \(off.first.map { "\($0.offset): \($0.element.0) then \($0.element.1)" } ?? "")"
            )
            #expect(
                skeleton.foot == one.roomAtTheFoot,
                "\(page), \(one.look.name): the room at the foot \(skeleton.foot) then \(one.roomAtTheFoot)"
            )
            // A list guesses the height of a row it has not made, and can make one past the foot of the window, so the
            // length of the bar follows how many it has made.
            let isTheSame = !one.look.isChanged && skeleton.made == one.rowsMade
            let scrollBar = isTheSame ? one.scrollBar() : skeleton.scrollBar
            #expect(
                skeleton.scrollBar == scrollBar,
                "\(page), \(one.look.name): the scroll bar at \(skeleton.scrollBar ?? []) then \(scrollBar ?? [])"
            )
        }
        for one in shown { one.close() }
    }

    /// So a page never shows its skeleton beside the skeleton of a list. Over a page the sheet alone can have one, and
    /// the light of the page under it rests.
    @Test(arguments: [Tool.applications, .space])
    func aPageWithASkeletonWaitsForTheListItIsChosenFrom(tool: Tool) async throws {
        let made = try await MadeUpPages()
        defer { made.forget() }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 706, height: 500), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: made.pageChosenFromAnUnreadList(of: tool))
        window.layoutIfNeeded()
        func lists(in view: NSView?) -> [NSTableView] {
            (view?.subviews ?? []).flatMap { [$0 as? NSTableView].compactMap(\.self) + lists(in: $0) }
        }
        #expect(lists(in: window.contentView).isEmpty)
    }

    /// A page in a window of its own that never shows, whose scan waits to be let go.
    private final class Shown {
        let look: Look
        private let size: NSSize
        private let window: ScaledWindow
        private let gate = MadeUpPages.Gate()
        private let made: MadeUpPages.Made
        private var lastRows: [[Int]]?

        init(_ page: Page, _ look: Look, of pages: MadeUpPages) throws {
            self.look = look
            made = pages.page(page, gate: gate)
            // The sheet has one size, to which macOS brings a window made for another.
            let isTheSheet = page == .reset
            size = NSSize(width: look.width, height: isTheSheet ? 520 : look.height)
            window = ScaledWindow(
                contentRect: NSRect(
                    x: 0, y: 0, width: size.width + (look.isChanged && !isTheSheet ? 60 : 0), height: size.height
                ),
                styleMask: [.titled], backing: .buffered, defer: true
            )
            window.scale = look.isChanged ? 3 - look.scale : look.scale
            let made = made
            window.contentView = NSHostingView(
                rootView: VStack(spacing: 0) { made.view }
                    .environment(\.legibilityWeight, look.isBold ? .bold : .regular)
            )
            layOut()
            made.begin()
        }

        func answer() { gate.open() }

        /// Brings the window from the width and the screen it was made for to those of its look.
        func takeItsLook() {
            window.setContentSize(size)
            window.scale = look.scale
            for view in [window.contentView].compactMap(\.self) + window.views(NSView.self) {
                view.viewDidChangeBackingProperties()
            }
            NotificationCenter.default.post(name: NSWindow.didChangeBackingPropertiesNotification, object: window)
            lastRows = nil
        }

        func close() {
            window.contentView = nil
        }

        private func layOut() {
            window.layoutIfNeeded()
            for scroll in window.views(NSScrollView.self) where scroll.scrollerStyle != look.scrollBars {
                scroll.scrollerStyle = look.scrollBars
            }
            window.layoutIfNeeded()
        }

        private var skeleton: SkeletonLightView? { window.views(SkeletonLightView.self).first }

        var showsItsSkeleton: Bool {
            layOut()
            guard let skeleton, !window.views(NSTableView.self, in: skeleton).isEmpty else { return false }
            return window.opacity(of: skeleton) == 1
        }

        /// Whether the rows stand where they did when last asked: they can take their place over more than one layout.
        var holdsStill: Bool {
            let rows = try? rows()
            defer { lastRows = rows }
            return rows != nil && rows == lastRows
        }

        /// What the window holds, for the words of a failure.
        var holds: String {
            window.views(NSTableView.self).map { "table of \($0.numberOfRows)" }.joined(separator: ", ")
                + (skeleton == nil ? "" : ", a skeleton") + ", \(window.views(NSView.self).count) views"
        }

        var showsWhatItFound: Bool {
            layOut()
            return made.hasAnswer() && skeleton == nil && !window.views(NSTableView.self).isEmpty
        }

        /// The table with the scroll bar of the rows: under a header, that of the page.
        private var scrolled: NSTableView? {
            let tables = window.views(NSTableView.self)
            return tables.first { table in skeleton.map { !table.isDescendant(of: $0) } ?? true } ?? tables.first
        }

        /// What the list keeps free under its last row, for the bar that floats there.
        var roomAtTheFoot: Double {
            layOut()
            return scrolled?.enclosingScrollView.map { Double($0.contentInsets.bottom) } ?? 0
        }

        /// How many rows `scrolled` has made.
        var rowsMade: Int {
            scrolled.map { table in
                (0..<table.numberOfRows).count { table.rowView(atRow: $0, makeIfNecessary: false) != nil }
            } ?? 0
        }

        /// The pixels that the knob of the scroll bar beside the rows begins and ends on, from the top and the left.
        func scrollBar() -> [Int]? {
            layOut()
            guard let scroller = scrolled?.enclosingScrollView?.verticalScroller, !scroller.isHidden,
                  scroller.knobProportion < 1 else { return nil }
            return pixels(of: scroller.convert(scroller.rect(for: .knob), to: nil))
        }

        private func pixels(of place: NSRect) -> [Int] {
            [window.frame.height - place.maxY, window.frame.height - place.minY, place.minX, place.maxX].map {
                Int(($0 * look.scale).rounded())
            }
        }

        /// The pixels each row that shows begins and ends on, from the top, and those its table does, from the left.
        func rows() throws -> [[Int]] {
            layOut()
            let table = try #require(window.views(NSTableView.self, in: skeleton).first)
            let foot = Int(window.frame.height * look.scale)
            return (0..<table.numberOfRows).map { pixels(of: table.convert(table.rect(ofRow: $0), to: nil)) }
                .filter { $0[0] < foot }
        }
    }
}
