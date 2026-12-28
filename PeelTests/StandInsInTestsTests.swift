import Foundation
import Testing

/// A hosted test reaches this Mac's own files, settings, and processes unless it is given stand-ins.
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

    /// `SelfUninstall.run` would move the Peel of whoever runs the tests to the Trash, with its settings.
    @Test func noTestRemovesPeelItself() throws {
        let this = URL(filePath: #filePath)
        let folder = this.deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != this.lastPathComponent }
        #expect(!files.isEmpty)
        for file in files {
            #expect(try !String(contentsOf: file, encoding: .utf8).contains("pausing:"), "\(file.lastPathComponent)")
        }
    }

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
