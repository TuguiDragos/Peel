import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

struct IntelUnreadNotesTests {
    /// An Intel Mac runs Intel code natively, so nothing it couldn't read is said to need Rosetta there.
    @Test func onAnIntelMacNothingIsSaidToNeedRosetta() {
        for onAppleSilicon in [true, false] {
            let notes = [
                IntelList.unreadFolders(count: 1, onAppleSilicon: onAppleSilicon),
                IntelList.unreadFolders(count: 2, onAppleSilicon: onAppleSilicon),
                IntelList.unreadJobFiles(count: 1, onAppleSilicon: onAppleSilicon),
                IntelList.unreadJobFiles(count: 2, onAppleSilicon: onAppleSilicon),
            ]
            for note in notes {
                #expect(note.key.contains("Rosetta") == onAppleSilicon, "\(note.key)")
            }
        }
    }

    @Test(.holdsTheSkeletonShapes) @MainActor
    func aPageThatFoundNothingSaysThatItReadLessOnlyWhenItDid() async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        let defaults = try MadeUpDefaults()
        defer { defaults.forget() }
        func heard(unread: [URL]) async -> [String] {
            let page = await page(over: madeUp, defaults: defaults, finding: [], unread: unread)
            return VoiceOverHears(in: page, size: CGSize(width: ListColumn.width, height: 700)).inOrder
        }
        let nothing = String(localized: IntelList.empty(
            onAppleSilicon: HostArchitecture.isAppleSilicon, settingsListsIntelApps: false
        ).title)
        let notEverything = String(localized: "Not Everything Could Be Read")

        let all = await heard(unread: [])
        let less = await heard(unread: [closed])

        #expect(all.contains(nothing) && !all.contains(notEverything), "\(all)")
        #expect(less.contains(notEverything) && !less.contains(nothing), "\(less)")
    }

    @Test(.untilItIsAHang, .holdsTheSkeletonShapes) @MainActor
    func aNoticeStandsOverWhatWasFoundOnlyWhenThePageReadLess() async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        let defaults = try MadeUpDefaults()
        defer { defaults.forget() }
        let tide = IntelFinding(url: URL(filePath: "/org.example/Tide.app"), kind: .app, name: "Tide", owner: nil)
        func rows(unread: [URL]) async throws -> Int {
            let page = await page(over: madeUp, defaults: defaults, finding: [tide], unread: unread)
            return try await rowsListed(on: page)
        }

        #expect(try await rows(unread: []) == 2, "the heading of the apps, and the app")
        #expect(try await rows(unread: [closed]) == 3)
    }

    private let closed = URL(filePath: "/org.example/Closed", directoryHint: .isDirectory)

    @MainActor
    private func page(
        over madeUp: MadeUpPages, defaults: MadeUpDefaults, finding found: [IntelFinding], unread: [URL]
    ) async -> some View {
        let intel = IntelLibrary { _, _, _ in IntelScan(findings: found, unreadable: unread) }
        await intel.refresh(installedApps: [], knownSizes: [:])
        return madeUp.list(of: intel, defaults: defaults)
    }

    @MainActor
    private func rowsListed(on page: some View) async throws -> Int {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 900), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        defer { window.contentView = nil }
        // The page has its rows once the list under it has its own.
        window.contentView = NSHostingView(rootView: VStack {
            page
            List { Text(verbatim: "A row") }
                .frame(height: 100)
        })
        var tables: [NSTableView] = []
        try await until("both lists are made", pause: .milliseconds(5)) {
            tables = window.views(NSTableView.self)
            return tables.count == 2 && tables[1].numberOfRows == 1
        }
        return tables[0].numberOfRows
    }
}

extension MadeUpPages {
    /// Intel Software with what `intel` read. No app is read, so the page starts no scan of its own.
    func list(of intel: IntelLibrary, defaults: MadeUpDefaults) -> some View {
        let apps = AppLibrary(
            defaults: defaults.defaults, appMemory: AppMemory(url: defaults.folder.appending(path: "apps.json")),
            scanning: { _, _ in AppScan(apps: []) }
        )
        return inPeel(IntelList().environment(intel).environment(apps))
    }
}
