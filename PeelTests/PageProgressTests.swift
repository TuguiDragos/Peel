import AppKit
@testable import Peel
import SwiftUI
import Testing

/// The bar across a page while it works, with what it is doing under it.
@MainActor
struct PageProgressTests {
    @Test func theBarKeepsItsPlaceWhateverItsWordsSay() throws {
        func barRows(_ progress: some View) throws -> Range<Int> {
            try #require(Self.barRows(in: try Rendered(inAWindowOf: progress.frame(height: 160), width: 360)))
        }
        let alone = try barRows(PageProgress())

        #expect(try barRows(PageProgress { Text(verbatim: "Looked at 12 items") }) == alone)
        #expect(try barRows(PageProgress {
            Text(verbatim: "Comparing files…").font(.headline)
            Text(verbatim: "Files found: 1,234")
            Text(verbatim: "Step 2 of 2").font(.caption)
        }) == alone)
    }

    @Test func everyIndicatorOfTheUsualSizeIsThePagesBar() throws {
        let app = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Peel")
        let walk = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        var found: [String] = []
        for case let file as URL in walk where file.pathExtension == "swift" && file.lastPathComponent != "PageProgress.swift" {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() where line.contains(#/\bProgressView(\(\)| \{)/#) {
                // What VoiceOver alone is given in place of a view is never drawn.
                if index > 0, lines[index - 1].contains(".accessibilityRepresentation {") { continue }
                let near = lines[index..<min(index + 3, lines.count)].joined()
                if !near.contains(".controlSize(.small)"), !near.contains(".controlSize(.mini)") {
                    found.append("\(file.lastPathComponent):\(index + 1)")
                }
            }
        }
        #expect(found.isEmpty, "\(found.joined(separator: "\n"))")
    }

    /// The rows where something other than the page's white runs unbroken for at least 200 points: a bar's track. A
    /// circle, or a line of words, is never that wide.
    private static func barRows(in image: Rendered) -> Range<Int>? {
        let least = Int(200 * image.scale)
        let rows = (0..<image.lines).filter { y in
            var run = 0, longest = 0
            for x in 0..<image.columns {
                run = image.gray(x, y) < 250 ? run + 1 : 0
                longest = max(longest, run)
            }
            return longest >= least
        }
        guard let first = rows.first, let last = rows.last, last - first + 1 == rows.count else { return nil }
        return first..<last + 1
    }
}
