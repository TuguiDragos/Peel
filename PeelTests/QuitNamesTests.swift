import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct QuitNamesTests {
    @Test func namesEachProcessOnceAndTheFirstFewOfMany() {
        #expect(QuitBeforeRemoving.named(["Chat", "Chat Helper", "Chat Helper"]) == ["Chat", "Chat Helper"].formatted(.list(type: .and)))
        let many = QuitBeforeRemoving.named(["A", "B", "C", "D", "E", "F"])
        #expect(many == RemovalFailureAlert.listed(["A", "B", "C", "D", "E", "F"]))
        #expect(many.contains("2"))
    }

    @Test func namesARunningAppAsFinderAndTheDockDo() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = folder.appending(path: "Visual Editor.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: bundle.appending(path: "Contents"), withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": "org.example.visualeditor", "CFBundleName": "Editor", "CFBundlePackageType": "APPL",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: bundle.appending(path: "Contents/Info.plist"))
        defer { try? FileManager.default.removeItem(at: folder) }

        let app = QuitBeforeRemoving.name(bundleURL: bundle, localizedName: "Editor", bundleIdentifier: "org.example.visualeditor")
        #expect(app == "Visual Editor")
        #expect(QuitBeforeRemoving.name(bundleURL: nil, localizedName: "editord", bundleIdentifier: nil) == "editord")
        #expect(QuitBeforeRemoving.name(bundleURL: nil, localizedName: nil, bundleIdentifier: "org.example.agent") == "org.example.agent")
    }

    /// The question after a quit shows on the page's window, so only a sheet there holds it, not one on Settings.
    @Test func waitsOnlyForTheSheetOfTheWindowThatAsks() {
        final class Window {
            let hasSheet: Bool
            init(hasSheet: Bool) { self.hasSheet = hasSheet }
        }
        let page = Window(hasSheet: false)
        let settings = Window(hasSheet: true)
        let waiting = { (window: Window?) in
            QuitBeforeRemoving.waitingFor(window, among: [page, settings], hasSheet: \.hasSheet)
                .map(ObjectIdentifier.init)
        }

        #expect(waiting(page).isEmpty)
        #expect(waiting(settings) == [ObjectIdentifier(settings)])
        #expect(waiting(nil) == [ObjectIdentifier(settings)])
    }

    @Test func asksToQuitWithTheWordsThatFitWhatGoes() {
        let editor = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app"), bundleIdentifier: "org.example.editor", name: "Editor"
        )
        let viewer = InstalledApp(
            url: URL(filePath: "/Applications/Viewer.app"), bundleIdentifier: "org.example.viewer", name: "Viewer"
        )
        let title = { (apps: [InstalledApp], going: Set<URL>) in
            String(localized: BulkRemovalPlan.quitTitle(running: apps, going: going))
        }

        #expect(title([editor], [editor.url]) == String(localized: "Quit \(editor.name) before removing it."))
        #expect(title([editor], []) == String(localized: "Quit \(editor.name) before removing its files."))
        #expect(title([editor, viewer], [editor.url, viewer.url]) == String(localized: "Quit these apps before removing them."))
        #expect(title([editor, viewer], [editor.url]) == String(localized: "Quit these apps first."))
    }
}
