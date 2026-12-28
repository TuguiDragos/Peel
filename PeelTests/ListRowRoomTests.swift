import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct ListRowRoomTests {
    /// A list builds as many rows as would fit were each as tall as the least height it was told.
    @Test(.untilItIsAHang, .holdsTheSkeletonShapes, arguments: [
        SkeletonMatrixTests.Page.applications, .developer, .extensions, .history, .installers, .intel, .packages,
        .plugins, .projects, .space,
    ])
    func aListTakesItsRowsForAboutAsTallAsTheyAre(page: SkeletonMatrixTests.Page) async throws {
        let (told, rows) = try await heights(on: page)
        let shortest = try #require(rows.min())
        #expect(told <= shortest && told >= shortest - 6, "\(page): \(told) for rows of \(shortest)")
    }

    /// A row is never drawn shorter than the height its list was told, so a receipt with one line would stand in the
    /// room of two.
    @Test(.untilItIsAHang, .holdsTheSkeletonShapes) func aReceiptWithOnlyAnIdentifierIsALineShorter() async throws {
        let rows = try await heights(on: .packages).rows
        #expect(try #require(rows.min()) < #require(rows.max()) - 10, "\(rows)")
    }

    /// The least height the list of `page` was told, and how tall its rows are, without the headings of its sections.
    private func heights(on page: SkeletonMatrixTests.Page) async throws -> (told: Double, rows: [Double]) {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        await madeUp.fillHistory()
        try madeUp.fillTheHome()
        let gate = MadeUpPages.Gate()
        gate.open()
        let made = madeUp.page(page, gate: gate)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 366, height: 700), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        defer { window.contentView = nil }
        window.contentView = NSHostingView(rootView: VStack(spacing: 0) { made.view })
        made.begin()
        let heading = 28.0
        var rows: [Double] = []
        try await until("\(page) lists what it found", pause: .milliseconds(10)) {
            let list = window.views(NSTableView.self).first
            rows = list.map { list in (0..<list.numberOfRows).map { list.rect(ofRow: $0).height } } ?? []
            rows.removeAll { $0 <= heading }
            return made.hasAnswer() && window.views(SkeletonLightView.self).isEmpty && !rows.isEmpty
        }
        return (try #require(window.views(NSTableView.self).first).rowHeight, rows)
    }

    /// Every list gives a row the room History's rows have, two points above and two below, whether it draws the
    /// line between its rows or, as History, leaves it out.
    @Test func aListsRowStandsTwoPointsFurtherFromItsNeighborsAboveAndBelow() async throws {
        let row = ToolRow(systemImage: "folder") {
            Text(verbatim: "Row")
        } details: {
            Text(verbatim: "Details")
        }
        let alone = try await OwnSize.of(row).height

        #expect(try await OwnSize.of(row.listRows()).height - alone == 4)
        #expect(try await OwnSize.of(row.listRows(lined: false)).height - alone == 4)
        #expect(try await OwnSize.of(row.listRows(lineAbove: false)).height - alone == 4)
    }
}
