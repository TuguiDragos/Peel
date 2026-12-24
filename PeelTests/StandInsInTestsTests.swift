import Foundation
import Testing

/// A hosted test runs Peel's own code, which reaches this Mac's own files, settings, and processes unless it is given
/// stand-ins, so each of these is given one wherever a test makes it.
struct StandInsInTestsTests {
    @Test("What a test makes takes a stand-in for what it reaches on this Mac", arguments: [
        ("AppLibrary(", "appMemory:"), ("AppMemory(", "url:"),
        ("TweakLibrary(", "dockTiles:"), ("DockTiles(", "store:"),
    ])
    func everyCallIsGivenItsStandIn(call name: String, standIn: String) throws {
        let this = URL(filePath: #filePath)
        let folder = this.deletingLastPathComponent()
        let walk = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        var without: [String] = []
        var given = 0
        for case let file as URL in walk
        where file.pathExtension == "swift" && file.lastPathComponent != this.lastPathComponent {
            for call in Self.calls(of: name, in: try String(contentsOf: file, encoding: .utf8)) {
                if call.text.contains(standIn) {
                    given += 1
                } else {
                    without.append("\(file.lastPathComponent):\(call.line)")
                }
            }
        }
        #expect(given > 0, "The walk found no \(name)…) given \(standIn)")
        #expect(without.isEmpty, "\(without.joined(separator: "\n"))")
    }

    /// Each call of `name` in `text`, its arguments up to the parenthesis that closes them, and its line.
    private static func calls(of name: String, in text: String) -> [(text: Substring, line: Int)] {
        var calls: [(text: Substring, line: Int)] = []
        var searchFrom = text.startIndex
        while let start = text.range(of: name, range: searchFrom..<text.endIndex) {
            var depth = 1
            var end = start.upperBound
            while end < text.endIndex, depth > 0 {
                if text[end] == "(" { depth += 1 } else if text[end] == ")" { depth -= 1 }
                end = text.index(after: end)
            }
            calls.append((text[start.lowerBound..<end], text[..<start.lowerBound].count { $0 == "\n" } + 1))
            searchFrom = start.upperBound
        }
        return calls
    }
}
