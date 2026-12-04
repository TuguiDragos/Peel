import AppKit
@testable import Peel
import PeelCore
import SwiftUI
import Testing

/// A page that waits shows a bar across its middle, the one Duplicates shows, with what it is doing under it.
@MainActor
struct PageProgressTests {
    @Test(arguments: [ScanWork.walk, .spotlight, .homebrewUpdate])
    func aScanShowsABarWithItsWordsUnderIt(_ work: ScanWork) throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let home = HomeModel(helper: .notAsking(), defaults: madeUp.defaults)
        let page = Color.white.frame(height: 200).scanState(.scanning(work)).environment(home)
        let image = try Rendered(inAWindowOf: page, width: 360)
        let asked = AppDataQuestion.isAsked(
            frontmost: FrontmostApp.shared.bundleIdentifier, hasFullDiskAccess: home.states[.fullDiskAccess] == .on
        )

        let bar = try #require(Self.bar(in: image), "no bar across the page")
        #expect(bar.width >= 200)
        #expect(CGFloat(bar.rows.count) <= 8 * image.scale)
        #expect(!Self.hasWords(in: image, rows: 0..<bar.rows.lowerBound))
        // A walk says nothing until it has read an item, unless macOS is asking about other apps' data meanwhile.
        #expect(Self.hasWords(in: image, rows: bar.rows.upperBound..<image.lines) == (work != .walk || asked))
    }

    @Test func everyIndicatorOfTheUsualSizeIsThePagesBar() throws {
        let app = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Peel")
        let walk = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        var found: [String] = []
        for case let file as URL in walk where file.pathExtension == "swift" && file.lastPathComponent != "PageProgress.swift" {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() where line.contains(#/\bProgressView(\(\)| \{)/#) {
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
    private static func bar(in image: Rendered) -> (rows: Range<Int>, width: CGFloat)? {
        let least = Int(200 * image.scale)
        var rows: [Int] = []
        var widest = 0
        for y in 0..<image.lines {
            var run = 0, longest = 0
            for x in 0..<image.columns {
                run = image.gray(x, y) < 250 ? run + 1 : 0
                longest = max(longest, run)
            }
            if longest >= least {
                rows.append(y)
                widest = max(widest, longest)
            }
        }
        guard let first = rows.first, let last = rows.last, last - first + 1 == rows.count else { return nil }
        return (first..<last + 1, CGFloat(widest) / image.scale)
    }

    private static func hasWords(in image: Rendered, rows: Range<Int>) -> Bool {
        rows.contains { y in (0..<image.columns).contains { image.gray($0, y) < 160 } }
    }
}
