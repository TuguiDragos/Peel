import Foundation
import Testing

struct LabelStyleTests {
    /// `StatusLabel`, `NotedStatus` and `Badge` set their own label style, which wins over one set around them.
    @Test func noLabelStyleIsSetAroundAViewThatSetsItsOwn() throws {
        let own = ["StatusLabel(", "NotedStatus(", "Badge("]
        let root = LineLengthTests.repository.path(percentEncoded: false)
        var found: [String] = []
        for file in try LineLengthTests.swiftFiles() {
            let lines = try String(contentsOf: file, encoding: .utf8)
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            for (index, line) in lines.enumerated() where own.contains(where: line.hasPrefix) {
                var depth = 0
                var at = index
                repeat {
                    let code = lines[at].replacing(/"(\\.|[^"\\])*"/, with: "")
                    depth += code.count { $0 == "(" } - code.count { $0 == ")" }
                    at += 1
                } while depth > 0 && at < lines.count
                while at < lines.count, lines[at].hasPrefix(".") {
                    if lines[at].hasPrefix(".labelStyle(") {
                        found.append("\(file.path(percentEncoded: false).dropFirst(root.count)):\(at + 1)")
                    }
                    at += 1
                }
            }
        }
        #expect(found.isEmpty, "The label style set inside wins, so these do nothing: \(found)")
    }
}
