@testable import Peel
import SwiftUI
import Testing

@MainActor
struct ListRowRoomTests {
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
