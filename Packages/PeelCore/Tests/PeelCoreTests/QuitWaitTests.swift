import Foundation
import Testing

struct QuitWaitTests {
    /// While a page waits for an app to quit, requests from outside Peel wait too, so a page that goes stops waiting.
    @Test func aPageThatWaitsForAnAppToQuitGivesTheWaitUpWhenItGoes() throws {
        let root = LineLengthTests.repository.path(percentEncoded: false)
        var pages: [String] = []
        var found: [String] = []
        for file in try LineLengthTests.swiftFiles()
        where file.path(percentEncoded: false).dropFirst(root.count).hasPrefix("Peel/") {
            let source = try String(contentsOf: file, encoding: .utf8)
            for match in source.matches(of: /@State private var (\w+) = QuitBeforeRemoving\(\)/) {
                let path = String(file.path(percentEncoded: false).dropFirst(root.count))
                pages.append(path)
                if !source.contains(".onDisappear { \(match.output.1).giveUp() }") { found.append(path) }
            }
        }
        #expect(!pages.isEmpty, "No page that waits for an app to quit was found")
        #expect(found.isEmpty, "These pages go on waiting after they go: \(found)")
    }
}
