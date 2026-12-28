import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

/// Lists that begin with a heading, in a column of the window, and get their rows all at once while nothing is in them.
@MainActor
struct FirstRowsTests {
    @Observable
    final class Found {
        var rows: [Int]
        /// What the page counts as found when that is not what it lists.
        let counted: [Int]?
        init(_ rows: [Int] = [], counted: [Int]? = nil) { (self.rows, self.counted) = (rows, counted) }
    }

    private struct Column: View {
        let found: Found

        var body: some View {
            List {
                if !found.rows.isEmpty {
                    Section {
                        ForEach(found.rows, id: \.self) { Color.blue.frame(height: 40 + Double($0)) }
                    } header: {
                        Text(verbatim: "Found")
                    }
                }
            }
            .scanState(
                found.rows.isEmpty ? .message : .content, rows: (found.counted ?? found.rows).map { AnyHashable($0) }
            ) {
                Text(verbatim: "Nothing")
            } skeleton: {
                EmptyView()
            }
        }
    }

    private func window(showing column: some View) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_000, height: 700), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: NavigationSplitView {
            Text(verbatim: "Sidebar")
        } content: {
            column.navigationSplitViewColumnWidth(ListColumn.width)
        } detail: {
            Text(verbatim: "Page")
        })
        return window
    }

    private func heights(in window: NSWindow) -> [Double] {
        let table = window.views(NSOutlineView.self).max { $0.numberOfRows < $1.numberOfRows }
        return table.map { table in (0..<table.numberOfRows).map { table.rect(ofRow: $0).height } } ?? []
    }

    /// An empty list measures the rows that come before the run loop of the window has turned.
    private func turnTheRunLoop() async {
        for _ in 0..<3 {
            await withCheckedContinuation { turn in DispatchQueue.main.async { turn.resume() } }
        }
    }

    /// Homebrew with nothing installed counts nothing as found, and still lists rows of its own.
    @Test(.untilItIsAHang, arguments: [nil, []] as [[Int]?])
    func aListThatFillsAtOnceShowsEachRowWhole(counted: [Int]?) async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults), found = Found(counted: counted)
        let filled = window(showing: Column(found: Found([1, 2, 3])).environment(home))
        let empty = window(showing: Column(found: found).environment(home))
        try await until("one list has its rows") { heights(in: filled).count == 4 }
        #expect(heights(in: empty).isEmpty)
        await turnTheRunLoop()

        found.rows = [1, 2, 3]

        try await until("the other has them, whole") { heights(in: empty) == heights(in: filled) }
    }

    @Test(.untilItIsAHang) func aSearchThatMatchedNothingGivesEachRowBackWhole() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults)
        let found = Found([1, 2, 3], counted: [1, 2, 3])
        let list = window(showing: Column(found: found).environment(home))
        try await until("the list has its rows") { heights(in: list).count == 4 }
        await turnTheRunLoop()
        let whole = heights(in: list)

        found.rows = []
        try await until("the list is empty") { heights(in: list).isEmpty }
        await turnTheRunLoop()
        found.rows = [1, 2, 3]

        try await until("they are back, whole") { heights(in: list) == whole }
    }

    @Test(.untilItIsAHang) func theFirstSearchShowsEachFileWhole() async throws {
        let made = try await MadeUpPages()
        defer { made.forget() }
        func library() -> FileSearchLibrary {
            FileSearchLibrary(run: { criteria, _, _ in
                var results = FileSearchResults()
                guard criteria.isSearchable else { return results }
                results.files = (1...8).map {
                    FoundFile(
                        url: URL(filePath: "/Users/Shared/org.example/report \($0).pdf"), size: 1, length: 1,
                        modificationDate: .distantPast, requiresPrivileges: false
                    )
                }
                return results
            }, exclusionsNow: { .none })
        }
        let searched = library(), typed = library()
        searched.criteria.name = "report"
        await searched.search()
        let filled = window(showing: made.inPeel(FileSearchList().environment(searched)))
        let empty = window(showing: made.inPeel(FileSearchList().environment(typed)))
        try await until("one list has its rows") { heights(in: filled).count == 9 }
        #expect(heights(in: empty).isEmpty)
        await turnTheRunLoop()

        typed.criteria.name = "report"

        try await until("the other has them, whole") { heights(in: empty) == heights(in: filled) }
    }
}
