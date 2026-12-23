import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct HomebrewStoppedTests {
    @Test(.untilItIsAHang, .holdsTheSkeletonShapes)
    func listsNothingBehindTheMessageThatItsFirstReadingWasStopped() async throws {
        // Lists no packages while its file is there, so only Stop ends the reading.
        let brew = try StandInBrew(info: #"while [ -e "$0" ]; do sleep 0.05; done"#)
        defer { brew.goAway() }
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let homebrew = HomebrewLibrary(exclusions: { .none }, defaults: madeUp.defaults)
        let reading = Homebrew.$standIn.withValue(brew.url) { Task { await homebrew.refresh() } }
        try await until("Homebrew says where it is") { homebrew.installation != nil }

        homebrew.scanRun.stop()
        await reading.value

        #expect(homebrew.isInstalled && homebrew.packages == nil)
        let rows = try await rowsListed(by: homebrew, defaults: madeUp.defaults, in: brew.folder)
        #expect(rows == 0)
    }

    private func rowsListed(by homebrew: HomebrewLibrary, defaults: UserDefaults, in folder: URL) async throws -> Int {
        let helper = HelperModel.notAsking()
        let page = HomebrewList()
            .environment(homebrew)
            .environment(helper)
            .environment(HomeModel(helper: helper, defaults: defaults))
            .environment(RemovalOutcome())
            .environment(ExclusionsStore(store: ExclusionStore(url: folder.appending(path: "exclusions.json"))))
            .environment(RemovalHistoryStore(
                log: RemovalLog(url: folder.appending(path: "removals.json")),
                refusals: RefusalLog(url: folder.appending(path: "refusals.json")),
                knowsTheExclusions: { true },
                defaults: defaults
            ))
            .environment(AppLibrary(
                defaults: defaults, appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
                appMemory: AppMemory(url: folder.appending(path: "apps.json")), home: folder
            ))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 900), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        // The page has its rows once the list under it has its own.
        window.contentView = NSHostingView(rootView: VStack {
            page
            List { Text(verbatim: "A row") }
                .frame(height: 100)
        })
        var tables: [NSTableView] = []
        try await until("both lists are made", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            tables = Self.tables(in: window.contentView)
            return tables.count == 2 && tables[1].numberOfRows == 1
        }
        return tables[0].numberOfRows
    }

    private static func tables(in view: NSView?) -> [NSTableView] {
        guard let view else { return [] }
        return (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(tables)
    }
}
