import Foundation
import Testing

struct HeadingButtonsTests {
    /// Headings whose buttons the keyboard does not reach yet.
    static let waiting: Set<String> = ["ResetSheet.swift"]

    /// A list takes the keyboard focus whole, so Tab never reaches a button in the heading of one of its sections: that
    /// button presses a command its page gives the menu bar (`perform`), or has a shortcut.
    @Test func aButtonInTheHeadingOfAListIsReachableFromTheKeyboard() throws {
        let views = LineLengthTests.repository.appending(path: "Peel/Views", directoryHint: .isDirectory)
        let root = views.path(percentEncoded: false)
        let files = FileManager.default.enumerator(at: views, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        var unreachable: [String] = []
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            // Tab reaches every control of a grouped form, the buttons of its headings included.
            guard source.contains("List {") || source.contains("List(") else { continue }
            let blocks = Self.headingActions(in: source).filter { !$0.contains("SkeletonText(") }
            // A button, a view named as one, or a property of the page that holds one.
            let buttons = blocks.map { $0.matches(of: #/\b\w*Button\b/#).count }.reduce(0, +)
            let pressed = blocks.map { $0.matches(of: #/\.perform\b/#).count }.reduce(0, +)
            let shortcuts = blocks.map { $0.matches(of: #/\.keyboardShortcut\(/#).count }.reduce(0, +)
            // To the whole window, or, for a page beside another list, while the keyboard focus is in it.
            let offered = source.matches(of: #/\.focused(Scene)?Value\(\\\./#).count
            if buttons > min(pressed, offered) + shortcuts {
                unreachable.append(String(file.path(percentEncoded: false).dropFirst(root.count)))
            }
        }
        #expect(!files.isEmpty)
        #expect(Set(unreachable) == Self.waiting, "unreachable from the keyboard: \(unreachable.sorted())")
    }

    /// The `actions:` block of every `SectionHeaderLine` and `HeadingWithActions` in a source file.
    static func headingActions(in source: String) -> [Substring] {
        let heading = #/(SectionHeaderLine|HeadingWithActions)\s*\{/#
        var blocks: [Substring] = []
        var rest = source[...]
        while let found = rest.firstRange(of: heading) {
            let after = rest[found.upperBound...]
            let next = after.firstRange(of: heading)?.lowerBound ?? after.endIndex
            if let label = after[..<next].range(of: "actions:"),
               let open = after[label.upperBound...].firstIndex(of: "{") {
                var depth = 0
                var index = open
                while index < after.endIndex {
                    if after[index] == "{" { depth += 1 }
                    if after[index] == "}" { depth -= 1 }
                    if depth == 0 { break }
                    index = after.index(after: index)
                }
                blocks.append(after[open..<min(after.index(after: index), after.endIndex)])
            }
            rest = after
        }
        return blocks
    }
}
