import Foundation
import Testing

struct ListRowsTests {
    /// Every tool's list sets its rows through `listRows`, so each has History's room and the same faint line, or
    /// lists the rows of a table, which draw that line themselves.
    @Test func everyToolsListSetsItsRowsThroughOneRule() throws {
        let views = LineLengthTests.repository.appending(path: "Peel/Views/").path(percentEncoded: false)
        var other: [String] = []
        for file in try LineLengthTests.swiftFiles() {
            let path = file.path(percentEncoded: false)
            guard path.hasPrefix(views), !path.contains("/Settings/") else { continue }
            let code = try String(contentsOf: file, encoding: .utf8)
            if code.contains("List(selection:"), !code.contains(".listRows("), !code.contains("RemovalRow(") {
                other.append(String(path.dropFirst(views.count)))
            }
        }
        #expect(other.isEmpty, "These lists set their rows another way: \(other)")
    }
}
