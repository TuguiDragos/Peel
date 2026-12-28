import AppKit
import Foundation
import Observation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct PageOfChoiceTests {
    @Observable
    final class Beside {
        var choice = "first"
        var words = "as found"
        @ObservationIgnored var pause: Duration?
    }

    private final class Built {
        var pages: [String] = []
        /// What the page last built offers in the menu bar, and which pages it acted on.
        var offered: MenuCommand?
        var actedOn: [String] = []
    }

    private struct Page: View {
        let choice: String
        let words: String
        let built: Built
        /// Never equal to another page, like a page that makes a plan of its own.
        let made = UUID()
        @Environment(\.pageStanding) private var standing

        var body: some View {
            let _ = built.pages.append("\(choice), \(words)")
            let _ = built.offered = MenuCommand(title: "Move to Trash", isEnabled: true) {
                built.actedOn.append(choice)
            }.from(standing)
            Text(verbatim: choice)
        }
    }

    private struct Shown {
        let beside = Beside()
        let built = Built()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
            defer: true
        )

        init() {
            window.contentView = NSHostingView(rootView: Column(beside: beside, built: built))
            window.layoutIfNeeded()
        }
    }

    private struct Column: View {
        let beside: Beside
        let built: Built

        var body: some View {
            PageOfChoice(beside.choice, pause: { beside.pause }) { choice in
                Page(choice: choice, words: beside.words, built: built)
            }
        }
    }

    @Test func thePageOfAChoiceWaitsForThePassItWasMadeIn() async throws {
        let shown = Shown()

        shown.beside.choice = "second"
        shown.window.layoutIfNeeded()

        #expect(shown.built.pages == ["first, as found"])
        try await until("the page of the choice is built") { shown.built.pages.last == "second, as found" }
    }

    @Test func ofChoicesMadeTogetherOnlyTheLastIsBuilt() async throws {
        let shown = Shown()

        for choice in ["second", "third"] {
            shown.beside.choice = choice
            shown.window.layoutIfNeeded()
        }

        try await until("the page of the last choice is built") { shown.built.pages.last == "third, as found" }
        #expect(!shown.built.pages.contains("second, as found"))
    }

    @Test func aRowThatAHeldKeyPassesGetsNoPage() async throws {
        let shown = Shown()
        shown.beside.pause = .seconds(3_600)

        for choice in ["second", "third"] {
            shown.beside.choice = choice
            shown.window.layoutIfNeeded()
            for _ in 0..<3 { await MainLoopPass.ends() }
        }
        #expect(shown.built.pages == ["first, as found"])

        shown.beside.pause = .milliseconds(1)
        shown.beside.choice = "fourth"
        shown.window.layoutIfNeeded()
        try await until("the row the key stops at gets its page") { shown.built.pages.last == "fourth, as found" }
        #expect(shown.built.pages == ["first, as found", "fourth, as found"])
    }

    @Test func onlyAKeyHeldAtAQuickPaceMakesAPageWait() throws {
        func down(isRepeated: Bool) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: "", charactersIgnoringModifiers: "", isARepeat: isRepeated, keyCode: 125
            ))
        }
        let held = try down(isRepeated: true)

        #expect(try #require(HeldKey.pause(after: held, repeatingEvery: 0.09)) > .seconds(0.09))
        #expect(HeldKey.pause(after: held, repeatingEvery: 1.8) == nil)
        #expect(try HeldKey.pause(after: down(isRepeated: false), repeatingEvery: 0.09) == nil)
        #expect(HeldKey.pause(after: nil, repeatingEvery: 0.09) == nil)
    }

    @Test func whatThePageReadsShowsAtOnceWhileTheChoiceStays() {
        let shown = Shown()

        shown.beside.words = "found again"
        shown.window.layoutIfNeeded()

        #expect(shown.built.pages == ["first, as found", "first, found again"])
    }

    @Test(.untilItIsAHang) func aPageActsOnlyWhileItsRowIsTheChosenOne() async throws {
        let shown = Shown()
        let first = try #require(shown.built.offered)
        first.perform()

        shown.beside.choice = "second"
        first.perform()
        shown.window.layoutIfNeeded()
        first.perform()
        #expect(shown.built.actedOn == ["first"])

        try await until("the page of the choice is built") { shown.built.pages.last == "second, as found" }
        shown.built.offered?.perform()
        #expect(shown.built.actedOn == ["first", "second"])
    }

    /// A page whose Rescan stands in the toolbar of the window, as on the page of an app.
    private struct Rescanned: View {
        let beside: Beside
        let built: Built

        var body: some View {
            PageOfChoice(beside.choice) { choice in
                Text(verbatim: choice)
                    .toolbar {
                        ToolbarItem {
                            RescanButton { built.actedOn.append(choice) }
                                .id(choice)
                        }
                    }
            }
        }
    }

    @Test func aPageOffersItsCommandsWhereTheMenuBarReadsThem() {
        #expect(EnvironmentValues().pageCommands === PageCommands.shared)
    }

    @Test(.untilItIsAHang) func theRescanInTheToolbarOfAPageActsOnlyWhileItsRowIsTheChosenOne() async throws {
        let beside = Beside()
        let built = Built()
        // Its own, since a page another test shows meanwhile would take the place of this one in the shared ones.
        let commands = PageCommands()
        // Of a view set on the window by hand, the toolbar lets its items go as soon as it has made them.
        let page = NSHostingController(
            rootView: Rescanned(beside: beside, built: built).environment(\.pageCommands, commands)
        )
        page.sceneBridgingOptions = .toolbars
        let window = NSWindow(contentViewController: page)
        let offered = {
            window.layoutIfNeeded()
            return commands.rescan
        }
        try await until("the toolbar offers the Rescan of the page", pause: .milliseconds(10)) { offered() != nil }
        let first = try #require(offered())

        beside.choice = "second"
        first.perform()
        window.layoutIfNeeded()
        first.perform()

        // A command only starts its action, which runs after what is running now.
        try await until("the Rescan of the page of the choice acts", pause: .milliseconds(10)) {
            offered()?.perform()
            return built.actedOn.last == "second"
        }
        #expect(!built.actedOn.contains("first"))
    }

    /// On a loop of its own, which nothing else wakes.
    @Test(.untilItIsAHang) func thePassEndsAlsoWhenAskedAsTheLoopIsAboutToWait() async {
        let result = await withCheckedContinuation { continuation in
            Thread.detachNewThread {
                let loop = CFRunLoopGetCurrent()!
                let about = CFRunLoopActivity.beforeWaiting.rawValue
                let asks = CFRunLoopObserverCreateWithHandler(nil, about, false, 0) { _, _ in
                    MainLoopPass.onceItEnds(in: loop) { CFRunLoopStop(loop) }
                }
                CFRunLoopAddObserver(loop, asks, .defaultMode)
                // A loop with nothing to wait for returns at once.
                RunLoop.current.add(NSMachPort(), forMode: .default)
                continuation.resume(returning: CFRunLoopRunInMode(.defaultMode, 5, false))
            }
        }

        #expect(result == .stopped)
    }

    @Test(.untilItIsAHang, .holdsTheSkeletonShapes)
    func theListFollowsTheSearchWhileTheChoiceStays() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let library = try await Self.library(of: ["Atlas", "Beacon"], in: folder, defaults: madeUp.defaults)
        library.selection = library.apps.first { $0.name == "Atlas" }?.id
        let searched = Beside()
        searched.words = ""
        let window = Self.list(of: library, searching: searched, in: folder, defaults: madeUp.defaults)
        try await until("the list shows both apps", pause: .milliseconds(20)) {
            window.shownList?.numberOfRows == library.apps.count
        }

        searched.words = "Beacon"

        try await until("the list shows the app searched for", pause: .milliseconds(20)) {
            window.shownList?.numberOfRows == 1
        }
        #expect(library.apps(library.shown).map(\.name) == ["Atlas"])
    }

    @Test(.untilItIsAHang, .holdsTheSkeletonShapes)
    func theListOfAppsKeepsOneChosenRow() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let library = try await Self.library(of: ["Atlas", "Beacon"], in: folder, defaults: madeUp.defaults)
        let searched = Beside()
        searched.words = ""
        let window = Self.list(of: library, searching: searched, in: folder, defaults: madeUp.defaults)
        try await until("the list shows both apps", pause: .milliseconds(20)) {
            window.shownList?.numberOfRows == library.apps.count
        }
        let list = try #require(window.shownList)

        list.selectAll(nil)
        #expect(list.numberOfSelectedRows == 0)

        for row in [1, 0] {
            list.selectRowIndexes([row], byExtendingSelection: true)
            try #require(list.numberOfSelectedRows == 1)
            try await until("the row reaches the library") { library.selection == library.apps[row].id }
        }
    }

    @Test(.untilItIsAHang, .holdsTheSkeletonShapes)
    func theKeyboardGathersSeveralAppsInTheList() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let library = try await Self.library(of: ["Atlas", "Beacon", "Coral"], in: folder, defaults: madeUp.defaults)
        let searched = Beside()
        searched.words = ""
        let keyed = KeyedPage(
            window: Self.list(of: library, searching: searched, in: folder, defaults: madeUp.defaults)
        )
        library.picked = []
        try await keyed.settle("the list shows the apps") { keyed.table?.numberOfRows == 3 }
        let apps = library.apps.map(\.id)

        keyed.press(.down)
        try await keyed.settle("an arrow key chooses the first app") { library.selection == apps[0] }
        keyed.press(.space)
        #expect(library.picked == [apps[0]] && library.selection == nil)
        keyed.press(.down)
        try await keyed.settle("the next key goes on from it") { library.selection == apps[1] && keyed.chosen == [1] }
        keyed.press(.space)
        #expect(library.shown == [apps[0], apps[1]], "the page shows both")
        keyed.press(.space)
        #expect(library.picked == [apps[0]], "Space again takes the second out")
        keyed.press(.up)
        try await keyed.settle("and the keys go on from there") { library.selection == apps[0] }

        searched.words = library.apps[2].name
        try await keyed.settle("the search hides it") { keyed.table?.numberOfRows == 1 }
        keyed.press(.space)
        #expect(library.picked == [apps[0]], "Space changes no app the list does not show")
    }

    private static func library(
        of names: [String], in folder: URL, defaults: UserDefaults
    ) async throws -> AppLibrary {
        let library = AppLibrary(
            defaults: defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json")),
            home: folder
        )
        #expect(await library.reveal(try names.map { try app($0, in: folder) }))
        return library
    }

    private static func list(
        of library: AppLibrary, searching searched: Beside, in folder: URL, defaults: UserDefaults
    ) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 500), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(
            rootView: ToolList(tool: .applications, searchText: Bindable(searched).words)
                .environment(library)
                .environment(ExclusionsStore(store: ExclusionStore(url: folder.appending(path: "exclusions.json"))))
                .environment(HomebrewLibrary())
                .environment(HomeModel(helper: .notAsking(), defaults: defaults))
                .environment(ListColumn())
        )
        return window
    }

    private static func app(_ name: String, in folder: URL) throws -> URL {
        let bundle = folder.appending(path: "\(name).app", directoryHint: .isDirectory)
        let contents = bundle.appending(path: "Contents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": "org.example.\(name.lowercased())", "CFBundleName": name, "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        return bundle
    }
}

private extension NSWindow {
    /// The list it shows, once its views are laid out.
    var shownList: NSTableView? {
        layoutIfNeeded()
        return contentView?.firstList()
    }
}
