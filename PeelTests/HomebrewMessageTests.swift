import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct HomebrewMessageTests {
    @Test(.untilItIsAHang, .holdsTheSkeletonShapes)
    func listsNothingBehindTheMessageThatHomebrewDidNotAnswer() async throws {
        let brew = try StandInBrew()
        defer { brew.goAway() }
        try Data("#!/bin/sh\nexit 1\n".utf8).write(to: brew.url)
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let homebrew = HomebrewLibrary(exclusions: { .none }, defaults: madeUp.defaults)

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }

        #expect(homebrew.didNotAnswer)
        #expect(try await rowsListed(by: homebrew, defaults: madeUp.defaults, in: brew.folder) == 0)
    }

    @Test(.untilItIsAHang, .holdsTheSkeletonShapes)
    func listsNothingBehindTheMessageThatPeelNoLongerRunsHomebrew() async throws {
        let tide = #"{"formulae":[{"name":"tide","installed":[{"version":"1.0"}],"versions":{"stable":"1.0"}}],"casks":[]}"#
        let brew = try StandInBrew(info: "echo '\(tide)'")
        defer { brew.goAway() }
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        var found = Homebrew.BrewToRun(executable: brew.url)
        let homebrew = HomebrewLibrary(
            exclusions: { .none }, defaults: madeUp.defaults, lookingForBrew: { found }
        )
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        #expect(try await rowsListed(by: homebrew, defaults: madeUp.defaults, in: brew.folder) > 0)

        found = Homebrew.BrewToRun(refused: HomebrewChoice.Unrunnable(brew: brew.url, refusal: .writableByEveryone))
        await homebrew.checkInstalled()

        #expect(try await rowsListed(by: homebrew, defaults: madeUp.defaults, in: brew.folder) == 0)
        #expect(!HomebrewList.offersSearch(in: homebrew, defaults: madeUp.defaults))
        #expect(homebrew.packages == nil && homebrew.summary == nil, "the page beside the list says what there is")
    }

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

    @Test(.untilItIsAHang, .holdsTheSkeletonShapes)
    func listsEveryPackageWhileHomebrewHasToUpdateFirst() async throws {
        let installed = ["tide", "harbor", "quarry"].map { name in
            """
            {"name":"\(name)","installed":[{"version":"1.0"}],"versions":{"stable":"2.0"},\
            "outdated":\(name == "harbor"),"deprecated":\(name == "quarry")}
            """
        }.joined(separator: ",")
        let brew = try StandInBrew(info: "echo '{\"formulae\":[\(installed)],\"casks\":[]}'")
        defer { brew.goAway() }
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let homebrew = HomebrewLibrary(exclusions: { .none }, defaults: madeUp.defaults)
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        #expect(homebrew.outdated.map(\.name) == ["harbor"] && homebrew.retired.map(\.name) == ["quarry"])

        try brew.loseDefinitions()
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }

        #expect(homebrew.needsDefinitions)
        let rows = try await rowsListed(by: homebrew, defaults: madeUp.defaults, in: brew.folder)
        #expect(rows == 5, "the note, the heading of the formulae, and a row for each")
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
