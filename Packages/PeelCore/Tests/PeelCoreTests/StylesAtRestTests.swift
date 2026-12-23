import Foundation
import Testing

/// macOS dims a control that is off at once, by its own measure. A page that rests is dimmed as a whole instead, so the
/// controls on it take their style through `buttonStyle(keptAtRest:)`, or a look of their own.
struct StylesAtRestTests {
    /// What stands on no page that rests: lists, forms, sheets of their own, the feet of pages, the album.
    static let neverAtRest: Set = [
        "Navigation/ToolSidebar", "Views/AboutView", "Views/AppChooser", "Views/AppList", "Views/AppPageHeader",
        "Views/BackgroundItems/BackgroundItemDetailView", "Views/BackgroundItems/LaunchAgentEditor",
        "Views/CarriedPartsList", "Views/ColumnSearchField", "Views/Duplicates/DuplicateGroupView",
        "Views/Duplicates/DuplicateScanForm", "Views/Extensions/ExtensionDetailView", "Views/FileSearch/FileSearchForm",
        "Views/FileSearch/FileSearchList", "Views/FloatingBar", "Views/History/HistoryDetailView",
        "Views/Home/HomePermissionsView", "Views/Home/HomeView", "Views/Homebrew/HomebrewList",
        "Views/Intel/IntelDetailView", "Views/MenuBarFound", "Views/MenuBarPanel", "Views/Packages/PackageList",
        "Views/PageSkeleton", "Views/Projects/NoProjectFolders", "Views/RemovalBar", "Views/RowSwitch",
        "Views/Settings/SettingSwitchRow", "Views/Settings/SettingsView", "Views/Space/SpaceList",
        "Views/Terminal/ShellTab", "Views/Terminal/ThemeBook", "Views/TurnAllOffBar",
        "Views/Tweaks/AppleIntelligenceSection", "Views/Tweaks/TweakDetailView", "Views/Tweaks/TweakPage",
        "Views/UninstallQuestion",
    ]

    /// What a page that rests holds and gives a look of its own (`looksAtRest(like:)`), beside what never rests.
    static let withALookOfItsOwn: Set = ["Views/PrivacyResetRow", "Views/ResetSheet", "Views/SelectMenu"]

    @Test func aPageThatRestsTakesNoStyleOfMacOSAsItIs() throws {
        let app = LineLengthTests.repository.appending(path: "Peel", directoryHint: .isDirectory)
        let walk = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        let style = /\.(button|menu|toggle|picker)Style\(\.[a-z]\w*\)|\b(Toggle|Picker|TextField|Slider|Stepper)\(/
        let root = app.path(percentEncoded: false)
        let found = try walk.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.filter {
            try String(contentsOf: $0, encoding: .utf8).contains(style)
        }
        let names = found.map { $0.deletingPathExtension().path(percentEncoded: false).dropFirst(root.count) }
        #expect(Set(names.map(String.init)) == Self.neverAtRest.union(Self.withALookOfItsOwn))
    }

    /// Read in the source, since Tab stops on a button only while the person has Keyboard navigation on.
    @Test func theCopyOfAControlTakesNoKeyNoClickAndNoVoiceOver() throws {
        let page = LineLengthTests.repository.appending(path: "Peel/Views/PageAtRest.swift")
        let source = try String(contentsOf: page, encoding: .utf8)
        for refusal in [".focusable(false)", ".allowsHitTesting(false)", ".accessibilityHidden(true)"] {
            #expect(source.contains(refusal), "\(refusal)")
        }
    }
}
