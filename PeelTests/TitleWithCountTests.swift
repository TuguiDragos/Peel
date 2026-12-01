import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct TitleWithCountTests {
    @Test func theCountSitsOnTheMiddleOfTheTitlesLowercaseLetters() throws {
        let pixels = try Rendered(of: TitleWithCount(count: 4, systemImage: "doc.on.doc") {
            Text(verbatim: "Mixed Title").pageHeading()
        })

        // The title is drawn in black, the badge's fill in a light gray and its words in a middle gray.
        let titleColumns = (0..<pixels.columns).filter { x in (0..<pixels.lines).contains { pixels.gray(x, $0) < 60 } }
        let titleRows = (0..<pixels.lines).filter { y in titleColumns.contains { pixels.gray($0, y) < 60 } }
        let afterTitle = try #require(titleColumns.max()) + 4
        let fillRows = (0..<pixels.lines).filter { y in
            (afterTitle..<pixels.columns).contains { (200..<250).contains(pixels.gray($0, y)) }
        }
        // "Mixed Title" has no letter that goes below the baseline.
        let lastTitleRow = try #require(titleRows.max())
        let (fillTop, fillBottom) = (try #require(fillRows.min()), try #require(fillRows.max()))
        let baseline = Double(lastTitleRow + 1) / 2
        let fillMiddle = Double(fillTop + fillBottom + 1) / 4

        let expected = baseline - TitleWithCount<Text>.titleFont.xHeight / 2
        #expect(abs(fillMiddle - expected) <= 0.75, "badge middle \(fillMiddle), lowercase middle \(expected)")
    }

    @Test func theCountGoesUnderATitleThatLeavesItNoRoom() throws {
        let pixels = try Rendered(of: TitleWithCount(count: 4, systemImage: "doc.on.doc") {
            Text(verbatim: "A Title Too Long for Its Count").pageHeading()
        }, width: 240)

        let titleRows = (0..<pixels.lines).filter { y in (0..<pixels.columns).contains { pixels.gray($0, y) < 60 } }
        let lastTitleRow = try #require(titleRows.max())
        let fillRows = (0..<pixels.lines).filter { y in (0..<pixels.columns).contains { pixels.isFill(x: $0, y: y) } }
        try #require(!fillRows.isEmpty, "no badge")
        #expect(fillRows.allSatisfy { $0 > lastTitleRow }, "title down to \(lastTitleRow), badge \(fillRows)")
    }

    @Test func theCountOfAKindOfInstallersSitsBesideItsTitle() throws {
        let header = InstallerDetailView.header(
            of: .firmware, count: 4, total: SizeTotal(known: 86_000_000, isComplete: true)
        )
        try Self.expectTheCountOnTheLineOfTheTitle(in: header)
    }

    @Test func theCountOfADeveloperToolSitsBesideItsName() throws {
        let cache = DeveloperEnvironment.Location(
            url: URL(filePath: "/org.example/Cache"), kind: .cache, size: 4_000, source: "https://example.com"
        )
        let environment = DeveloperEnvironment(
            id: "org.example", name: "Example", systemImage: "hammer", appBundleIdentifiers: [], locations: [cache]
        )
        try Self.expectTheCountOnTheLineOfTheTitle(in: DeveloperDetailView.header(of: environment))
    }

    @Test func theCountOfARemovalSitsBesideItsTitle() throws {
        let id = UUID()
        let item = TrashedItem(
            originalURL: URL(filePath: "/org.example/Thing"), trashedURL: URL(filePath: "/org.example/.Trash/Thing"),
            date: .now
        )
        let record = RemovalRecord(batch: id, item: item, size: 4_000, source: "Example", tool: Tool.developer.rawValue)
        let part = RemovalPart(source: "Example", sourceKey: nil, tool: Tool.developer.rawValue)
        let batch = RemovalBatch(id: id, parts: [part], date: .now, records: [record])
        try Self.expectTheCountOnTheLineOfTheTitle(in: HistoryDetailView.header(of: batch, restorable: nil))
    }

    /// Finds the title by its first letter, the leftmost thing drawn in black, and expects a badge's fill across the
    /// middle of that letter, to the right of where the title starts.
    private static func expectTheCountOnTheLineOfTheTitle(in header: some View) throws {
        let pixels = try Rendered(of: header, width: 720)
        let titleStart = try #require((0..<pixels.columns).first { x in
            (0..<pixels.lines).contains { pixels.gray(x, $0) < 60 }
        })
        let firstLetter = (0..<pixels.lines).filter { y in
            (titleStart..<titleStart + 16).contains { pixels.gray($0, y) < 60 }
        }
        let (top, bottom) = (try #require(firstLetter.min()), try #require(firstLetter.max()))
        let middle = (top + bottom) / 2
        let isBeside = (titleStart..<pixels.columns).contains { pixels.isFill(x: $0, y: middle - 3) }
        #expect(isBeside, "no badge across the title, whose first letter takes rows \(top) to \(bottom)")
    }
}
