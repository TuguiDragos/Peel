import Foundation
import Testing

struct IconsBeforeRowsTests {
    /// The lists whose rows show the icon of a file, each with the library whose scan finds them.
    static let lists = [
        "Peel/Views/Cloud/CloudFolderRow.swift": "CloudLibrary",
        "Peel/Views/Cloud/CloudView.swift": "CloudLibrary",
        "Peel/Views/Duplicates/DuplicateList.swift": "DuplicateLibrary",
        "Peel/Views/FileSearch/FileSearchList.swift": "FileSearchLibrary",
        "Peel/Views/Installers/InstallerDetailView.swift": "InstallerLibrary",
        "Peel/Views/Intel/IntelList.swift": "IntelLibrary",
        "Peel/Views/Plugins/PluginList.swift": "PluginLibrary",
        "Peel/Views/Space/SpaceDetailView.swift": "SpaceLibrary",
    ]

    @Test(arguments: lists.sorted { $0.key < $1.key }.map(\.value))
    func aScanDrawsTheIconsOfItsRowsBeforeItAnswers(library: String) throws {
        let source = try String(
            contentsOf: LineLengthTests.repository.appending(path: "Peel/Model/\(library).swift"), encoding: .utf8
        )
        #expect(source.contains("await IconCache.warm(files: "), "the main thread draws the icons of \(library)")
    }

    /// One icon at the head of a page, or a list that is there before Peel looks at anything, waits for no scan.
    static let others: Set = [
        "Peel/Views/AppChooser.swift", "Peel/Views/AppDetailView.swift", "Peel/Views/AppHeader.swift",
        "Peel/Views/AppIcon.swift", "Peel/Views/AppList.swift",
        "Peel/Views/BackgroundItems/BackgroundItemDetailView.swift", "Peel/Views/Duplicates/DuplicateScanForm.swift",
        "Peel/Views/Duplicates/DuplicateStatusViews.swift", "Peel/Views/FileSearch/FileSearchFileView.swift",
        "Peel/Views/Intel/IntelDetailView.swift", "Peel/Views/MoreAboutSection.swift",
        "Peel/Views/MultipleAppsView.swift", "Peel/Views/Plugins/PluginDetailView.swift",
        "Peel/Views/RemovalRow.swift", "Peel/Views/Settings/AppFoldersSection.swift",
        "Peel/Views/Settings/ExclusionsSettingsView.swift", "Peel/Views/Settings/SettingsView.swift",
    ]

    @Test func everyListThatShowsTheIconOfAFileIsNamedHere() throws {
        let views = LineLengthTests.repository.appending(path: "Peel/Views", directoryHint: .isDirectory)
        let walk = try #require(FileManager.default.enumerator(at: views, includingPropertiesForKeys: nil))
        let showing = try walk.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.filter {
            let source = try String(contentsOf: $0, encoding: .utf8)
            return source.contains("AppIcon(url:") || source.contains("icon: .file(")
        }
        let root = LineLengthTests.repository.path(percentEncoded: false)
        let names = Set(showing.map { String($0.path(percentEncoded: false).dropFirst(root.count)) })
        #expect(names.subtracting(Self.others) == Set(Self.lists.keys))
    }
}
