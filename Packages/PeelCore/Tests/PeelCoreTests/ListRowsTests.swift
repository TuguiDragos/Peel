import Foundation
import Testing

struct ListRowsTests {
    /// Every tool's list sets its rows through `listRows` or `SectionRows`, so each has History's room and the same
    /// faint line, or lists the rows of a table, which draw that line themselves.
    @Test func everyToolsListSetsItsRowsThroughOneRule() throws {
        let views = LineLengthTests.repository.appending(path: "Peel/Views/").path(percentEncoded: false)
        var other: [String] = []
        for file in try LineLengthTests.swiftFiles() {
            let path = file.path(percentEncoded: false)
            guard path.hasPrefix(views), !path.contains("/Settings/"), file.lastPathComponent != "CheckboxList.swift" else {
                continue
            }
            let code = try String(contentsOf: file, encoding: .utf8)
            let rule = [".listRows(", "SectionRows(", "RemovalRow(", ".tableRow("].contains { code.contains($0) }
            if code.contains("List(selection:") || code.contains("CheckboxList("), !rule {
                other.append(String(path.dropFirst(views.count)))
            }
        }
        #expect(other.isEmpty, "These lists set their rows another way: \(other)")
    }

    /// Tab takes a list whole, so the keyboard reaches a checkbox in it only where the list listens to Space.
    @Test func everyListWhoseRowsHaveACheckboxListensToSpace() throws {
        let views = LineLengthTests.repository.appending(path: "Peel/Views/").path(percentEncoded: false)
        // A skeleton, a list with nothing to select, and rows that History lists.
        let others: Set = ["PageSkeleton.swift", "AdministratorItemsView.swift", "HomebrewDeletionViews.swift"]
        let deaf = try LineLengthTests.swiftFiles().filter { file in
            let path = file.path(percentEncoded: false)
            guard path.hasPrefix(views), !path.contains("/Settings/"), !others.contains(file.lastPathComponent) else {
                return false
            }
            let code = try String(contentsOf: file, encoding: .utf8)
            let hasCheckboxes = ["RemovalRow(", "ExplainingCheckbox(", "NativeCheckbox("].contains { code.contains($0) }
            return hasCheckboxes && (code.contains("List {") || code.contains("List("))
                && !code.contains("CheckboxList(") && !code.contains(".onSpace")
        }
        #expect(deaf.isEmpty, "Space does nothing in: \(deaf.map(\.lastPathComponent))")
    }

    /// A list whose first section's heading can be its first row gives that section's rows to `SectionRows`, which
    /// leaves out the first row's line under the line macOS draws below such a heading.
    @Test func everyListThatCanOpenWithAHeadingGivesItsRowsToSectionRows() throws {
        let views = LineLengthTests.repository.appending(path: "Peel/Views/")
        let opening = [
            "AppList.swift", "Intel/IntelList.swift", "Packages/PackageList.swift", "Homebrew/HomebrewList.swift",
            "BackgroundItems/BackgroundItemList.swift", "Plugins/PluginList.swift", "Duplicates/DuplicateList.swift",
        ]
        let other = try opening.filter {
            !(try String(contentsOf: views.appending(path: $0), encoding: .utf8)).contains("opensTheList: ")
        }
        #expect(other.isEmpty, "These lists open with a heading and lay its rows out another way: \(other)")
    }
}
