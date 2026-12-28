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
            return made.hasAnswer() && window.views(SkeletonLightView.self).isEmpty && rows.contains { $0 > heading }
        }

        let told = try #require(window.views(NSTableView.self).first).rowHeight
        let shortest = try #require(rows.filter { $0 > heading }.min())
        #expect(told <= shortest && told >= shortest - 6, "\(page): \(told) for rows of \(shortest)")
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
