import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct InstallerNoteTests {
    @Test func aCopySharingItsStorageSaysWhyItFreesLessThanItsSize() throws {
        var item = InstallerItem(
            url: URL(filePath: "/Users/me/Documents/Tool copy.xip"), kind: .appInstaller, name: "Tool copy.xip",
            size: 4_096, date: nil, installedApp: nil, isReadOnly: false, notes: []
        )
        #expect(InstallerDetailView.warning(for: item) == nil)

        item.takesOnDisk = 600_000_000
        let note = try #require(InstallerDetailView.warning(for: item))
        #expect(note.contains(Int64(600_000_000).byteCount))

        item.heldBack = .arrivedRecently
        #expect(InstallerDetailView.warning(for: item)?.components(separatedBy: "\n\n").count == 2)
    }

    @Test func aDownloadedUpdateSaysItsVersionAndHowItStandsBesideTheApp() {
        func words(_ version: String?, _ standing: InstallerItem.Update.Standing? = nil) -> String {
            InstallerItem.Update(app: "Tide", version: version, standing: standing).words
        }
        let (app, version) = ("Tide", "1.2")
        #expect(words(version, .installed) == String(localized: "\(app) \(version), already installed"))
        #expect(words(version, .notInstalledYet) == String(localized: "\(app) \(version), not installed yet"))
        #expect(words(version, .older) == String(localized: "\(app) \(version), older than the one installed"))
        #expect(words(version) == "Tide 1.2")
        #expect(words(nil) == String(localized: "An update \(app) downloaded"))
    }

    @Test(.untilItIsAHang, .holdsTheSkeletonShapes)
    func theRowOfADownloadedUpdateSaysWhatItHoldsUnderItsPath() async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        let update = InstallerItem.Update(app: "Tide", version: "1.2", standing: .installed)
        var item = InstallerItem(
            url: URL(filePath: "/org.example/tide-updater"), kind: .updateDownload, name: "tide-updater", size: 4_096,
            date: nil, installedApp: nil, isReadOnly: false, notes: []
        )
        item.update = update
        let installers = InstallerLibrary { [item] _, _ in InstallerScan(items: [item], unreadableLocations: []) }
        await installers.refresh(installedApps: [])
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 700), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        defer { window.contentView = nil }
        window.contentView = NSHostingView(
            rootView: madeUp.inPeel(InstallerDetailView(kind: .updateDownload).environment(installers))
        )

        var checkboxes: [RowCheckbox] = []
        try await until("the page has its row", limit: .seconds(30), pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            checkboxes = window.views(RowCheckbox.self)
            return !checkboxes.isEmpty
        }
        let checkbox = try #require(checkboxes.first), label = checkbox.accessibilityLabel() ?? ""
        #expect(label.hasPrefix("/org.example/tide-updater, \(update.words), "), "\(label)")
        #expect(checkbox.accessibilityHelp()?.contains("Tide") != true, "said once")
    }

    @Test func aRowSaysItsDayWhileAnyRowOfThePageHasOne() throws {
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        func item(_ date: Date?) -> InstallerItem {
            InstallerItem(
                url: URL(filePath: "/Users/me/Downloads/Tool.dmg.part"), kind: .incompleteDownload,
                name: "Tool.dmg.part", size: 4_096, date: date, installedApp: nil, isReadOnly: false, notes: []
            )
        }

        let dated = try #require(InstallerDetailView.day(of: item(day), showsDays: true))
        #expect(String(localized: dated) == day.formatted(.dateTime.day().month(.abbreviated).year()))
        let undated = try #require(InstallerDetailView.day(of: item(nil), showsDays: true))
        #expect(String(localized: undated) == String(localized: "Unknown"))
        #expect(InstallerDetailView.day(of: item(day), showsDays: false) == nil)
    }
}
