import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct MoreAboutSectionTests {
    private let app = InstalledApp(
        url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "org.example.app", name: "Example"
    )
    private let files = [DefaultHandOver(app: "Preview", kinds: ["PDF document", "PNG image"], count: 2)]
    private let links = [
        DefaultHandOver(app: "Safari", kinds: ["https:", "http:"], count: 2),
        DefaultHandOver(app: nil, kinds: ["example:"], count: 1),
    ]
    private let receipts = [
        PackageReceipt(identifier: "org.example.pkg", version: "2.1", installDate: nil, volume: URL(filePath: "/"), items: []),
        PackageReceipt(identifier: "org.example.sync", version: nil, installDate: nil, volume: URL(filePath: "/"), items: []),
    ]

    private func rows(open: Set<MoreAboutSection.Row>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            MoreAboutSection(
                app: app, files: files, links: links, receipts: receipts, filesOutside: [:], open: .constant(open)
            )
        }
        .frame(width: 640)
    }

    @Test func eachRowOpensOnlyWhatItSumsUp() async throws {
        let closed = try await OwnSize.of(rows(open: []))
        let apps = try await OwnSize.of(rows(open: [.defaultApps]))
        let packages = try await OwnSize.of(rows(open: [.packages]))
        let both = try await OwnSize.of(rows(open: [.defaultApps, .packages]))

        #expect(apps.height > closed.height + 60, "\(closed) \(apps)")
        #expect(packages.height > closed.height + 40, "\(closed) \(packages)")
        let eachOpened = (apps.height - closed.height) + (packages.height - closed.height)
        #expect(abs(both.height - closed.height - eachOpened) <= 1)
    }

    @Test func everythingAnOpenRowListsIsARowOfTheListItself() async throws {
        let listed = (1...14).map {
            PackageReceipt.Item(
                url: URL(filePath: "/Library/org.example/File \($0)"), size: 1_000, requiresPrivileges: true
            )
        }
        let closed = try await rowsInAList(open: [], filesOutside: [receipts[0].id: listed])
        let open = try await rowsInAList(open: [.defaultApps, .packages], filesOutside: [receipts[0].id: listed])

        let takeOvers = files.count + links.count
        #expect(open - closed == takeOvers + receipts.count + MoreAboutSection.mostListed + 1, "\(closed) \(open)")
    }

    private func rowsInAList(
        open: Set<MoreAboutSection.Row>, filesOutside: [PackageReceipt.ID: [PackageReceipt.Item]]
    ) async throws -> Int {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 600), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: List {
            MoreAboutSection(
                app: app, files: files, links: links, receipts: receipts, filesOutside: filesOutside,
                open: .constant(open)
            )
        })
        var counted = 0
        try await until("the list makes a table and its rows stay", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            let rows = Self.table(in: window.contentView)?.numberOfRows ?? 0
            defer { counted = rows }
            return rows > 0 && rows == counted
        }
        return counted
    }

    private static func table(in view: NSView?) -> NSTableView? {
        guard let view else { return nil }
        return view as? NSTableView ?? view.subviews.lazy.compactMap { table(in: $0) }.first
    }

    @Test func theSummaryNamesWhoTakesOverAndHowManyEachTakes() {
        #expect(MoreAboutSection.summary(of: files + links) == "Preview 2 · Safari 2 · No app 1")
        let both = [
            DefaultHandOver(app: "Safari", kinds: ["HTML document"], count: 1),
            DefaultHandOver(app: "Safari", kinds: ["https:", "http:"], count: 2),
        ]
        #expect(MoreAboutSection.summary(of: both) == "Safari 3")
    }

    @Test func thePackagesAreTitledByHowManyThereAre() {
        #expect(MoreAboutSection.packagesTitle(count: 1) == "Installed by a Package")
        #expect(MoreAboutSection.packagesTitle(count: 3) == "Installed by 3 Packages")
    }

    @Test func nothingIsShownForAnAppThatOpensNothingAndCameWithNoPackage() async throws {
        let empty = MoreAboutSection(
            app: app, files: [], links: [], receipts: [], filesOutside: [:], open: .constant([])
        )
        #expect(try await OwnSize.of(VStack { empty }).height == 0)
    }
}
