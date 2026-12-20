import Foundation
import Testing

struct IsolatedDeinitTests {
    /// SwiftUI can let go of an object in the middle of an update of a window, and a change made then to state the
    /// window follows ends Peel.
    @Test func anIsolatedDeinitOnlyTakesBackWhatItsObjectSetUp() throws {
        let root = LineLengthTests.repository.path(percentEncoded: false)
        let takingBack = ["removeObserver(", "removeMonitor", ".cancel()", ".invalidate()"]
        var found: [String] = []
        for file in try LineLengthTests.swiftFiles()
        where file.path(percentEncoded: false).dropFirst(root.count).hasPrefix("Peel/") {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (index, line) in lines.enumerated()
            where line.trimmingCharacters(in: .whitespaces) == "isolated deinit {" {
                var depth = 1
                var body = ""
                for next in lines[(index + 1)...] {
                    depth += next.count { $0 == "{" } - next.count { $0 == "}" }
                    guard depth > 0 else { break }
                    body += next + "\n"
                }
                let statements = body.split { "\n{};".contains($0) }
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty && !$0.hasPrefix("for ") }
                for statement in statements where !takingBack.contains(where: statement.contains) {
                    found.append("\(file.path(percentEncoded: false).dropFirst(root.count)):\(index + 1) \(statement)")
                }
            }
        }
        #expect(found.isEmpty, "These deinits do more than remove what their object set up: \(found)")
    }
}
