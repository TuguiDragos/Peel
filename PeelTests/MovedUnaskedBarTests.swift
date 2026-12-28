import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct MovedUnaskedBarTests {
    private func app(_ name: String) -> InstalledApp {
        InstalledApp(
            url: URL(filePath: "/Applications/\(name).app"), bundleIdentifier: "org.example.\(name.lowercased())",
            name: name
        )
    }

    @Test(arguments: [
        (["Tide"], 0, "Tide is in the Trash"),
        (["Tide"], 1, "Tide and its 1 file are in the Trash"),
        (["Tide [2](x) *new*"], 0, "Tide [2](x) *new* is in the Trash"),
        (["Tide [2](x) *new*"], 4, "Tide [2](x) *new* and its 4 files are in the Trash"),
        (["Ebb", "Tide"], 0, "2 apps are in the Trash"),
        (["Ebb", "Tide"], 1, "2 apps and their 1 file are in the Trash"),
        (["Ebb", "Reef", "Tide"], 12, "3 apps and their 12 files are in the Trash"),
    ])
    func namesOneAppAndCountsSeveralAndTheirFiles(apps: [String], files: Int, english: String) throws {
        func drawn(_ words: Text) throws -> Rendered {
            try Rendered(of: words.environment(\.locale, Locale(identifier: "en")))
        }
        let words = try drawn(MovedUnaskedBar.words(apps: apps, files: files))
        let areAsWritten = try words.looksLike(drawn(Text(verbatim: english)))
        #expect(areAsWritten)
    }

    @Test(.untilItIsAHang, arguments: [SkeletonMatrixTests.Page.appPage, .severalApps])
    func standsUnderTheBarOfThePageThatFollowsUntilARowIsChosen(page: SkeletonMatrixTests.Page) async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        try madeUp.fillTheHome()
        func room(moving app: InstalledApp?, choosing row: InstalledApp.ID? = nil) async throws -> CGFloat {
            let history = madeUp.history(empty: true)
            if let app {
                let item = TrashedItem(originalURL: app.url, trashedURL: URL(filePath: "/Trash/App.app"), date: .now)
                let result = TrashResult(trashed: [item])
                await history.record(
                    result, tool: .applications, source: app.name, sizes: [:],
                    unasked: .init(among: [app], movedBy: result, resets: [])
                )
            }
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 706, height: 900), styleMask: [.borderless], backing: .buffered,
                defer: true
            )
            defer { window.contentView = nil }
            let view = madeUp.pageOfApps(page, history: history, choosing: row)
            window.contentView = NSHostingView(rootView: view)
            var before: CGFloat?
            try await until("\(page) stands still", pause: .milliseconds(60)) {
                window.layoutIfNeeded()
                let room = window.views(NSScrollView.self).first?.contentInsets.bottom
                defer { before = room }
                return room != nil && room == before && room != 0
            }
            return try #require(before)
        }

        let alone = try await room(moving: nil)
        #expect(try await room(moving: app("Tide")) == alone * 2, "\(alone)")
        #expect(try await room(moving: app("Tide"), choosing: app("Reef").id) == alone)
    }

    @Test func waitsForTheListToLetTheAppsGo() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let listed = app("Ebb")
        let library = AppLibrary(
            defaults: madeUp.defaults, releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "notes.json")),
            appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json")), home: folder,
            scanning: { _, _ in AppScan(apps: [listed]) }
        )
        await library.refresh()

        #expect(MovedUnaskedBar.shows([app("Tide")], in: library))
        #expect(!MovedUnaskedBar.shows([app("Tide"), listed], in: library))
        library.selection = listed.id
        #expect(!MovedUnaskedBar.shows([app("Tide")], in: library), "a row chosen after the move")
    }

    @Test func aKeyHeldDownIsNoNewPress() throws {
        func delete(isARepeat: Bool) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}", isARepeat: isARepeat, keyCode: 51
            ))
        }
        let click = try #require(NSEvent.mouseEvent(
            with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 0
        ))
        #expect(try delete(isARepeat: true).isRepeatedKey)
        #expect(try !delete(isARepeat: false).isRepeatedKey && !click.isRepeatedKey)
    }
}
