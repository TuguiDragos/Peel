import Foundation
@testable import Peel
@testable import PeelCore
import Synchronization
import Testing

/// Each page that recommends, scanned twice with a row of each kind selected: the one Peel recommended and no longer
/// does leaves the selection, and the one chosen against its advice stays.
@MainActor
struct SelectionAfterARescanTests {
    private nonisolated static let recommended = URL(filePath: "/Users/you/Library/Caches/org.example.tide")
    private nonisolated static let advisedAgainst = URL(filePath: "/Users/you/Library/Caches/org.example.reef")

    /// The two rows, each with its reason: none for the recommended one until the second scan.
    private nonisolated final class Rows: Sendable {
        private let scans = Mutex(0)

        func next() -> [(url: URL, heldBack: HoldBack?)] {
            let scan = scans.withLock { $0 += 1; return $0 }
            return [(recommended, scan == 1 ? nil : .openInAProgram), (advisedAgainst, .openInAProgram)]
        }
    }

    private func selected<Page: RowSelection>(in page: Page, scan: (Page) async -> Void) async -> Set<URL> {
        await scan(page)
        page.selectedURLs = [Self.recommended, Self.advisedAgainst]
        await scan(page)
        return page.selectedURLs
    }

    @Test func buildArtifacts() async throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let rows = Rows()
        let library = ProjectLibrary(defaults: made.defaults, readingBackupMarks: { _ in [:] }, scanning: { _, _ in
            ProjectArtifacts.Scan(artifacts: rows.next().map { row in
                var artifact = ProjectArtifact(
                    url: row.url, project: URL(filePath: "/Users/you/Code/app"), name: row.url.lastPathComponent,
                    tool: "npm", size: 1, lastActivity: .distantPast, hasGenericName: false, isEnvironment: false
                )
                artifact.heldBack = row.heldBack
                return artifact
            })
        })

        #expect(await selected(in: library) { await $0.refresh() } == [Self.advisedAgainst])
    }

    @Test func developer() async {
        let rows = Rows()
        let library = DeveloperLibrary { _ in
            let locations = rows.next().map { row in
                var location = DeveloperEnvironment.Location(url: row.url, kind: .cache, size: 1, source: "")
                location.heldBack = row.heldBack
                return location
            }
            return [DeveloperEnvironment(
                id: "tide", name: "Tide", systemImage: "hammer", appBundleIdentifiers: [], locations: locations
            )]
        }

        #expect(await selected(in: library) { await $0.refresh() } == [Self.advisedAgainst])
    }

    @Test func space() async {
        let area = SpaceItem(
            id: "caches", category: .library, urls: [URL(filePath: "/Users/you/Library/Caches")],
            size: SizeTotal(known: 2, isComplete: true), handling: .trash
        )
        let rows = Rows()
        let library = SpaceLibrary(makingPlans: { _, _, _ in
            let rows = rows.next()
            var plan = SpaceRemoval.Plan(
                removable: rows.map(\.url), inUse: [], leftToDeveloper: [],
                sizes: Dictionary(uniqueKeysWithValues: rows.map { ($0.url, 1) })
            )
            for row in rows { plan.heldBack[row.url] = row.heldBack }
            return plan
        })

        #expect(await selected(in: library) { await $0.plan(area) } == [Self.advisedAgainst])
    }

    @Test func installers() async {
        let rows = Rows()
        let library = InstallerLibrary { _, _ in
            InstallerScan(items: rows.next().map { row in
                var item = InstallerItem(
                    url: row.url, kind: .appInstaller, name: row.url.lastPathComponent, size: 1, date: nil,
                    installedApp: nil, isReadOnly: false, notes: []
                )
                item.heldBack = row.heldBack
                return item
            }, unreadableLocations: [])
        }

        #expect(await selected(in: library) { await $0.refresh(installedApps: []) } == [Self.advisedAgainst])
    }

    @Test func packageReceipts() async {
        let rows = Rows()
        let library = PackageLibrary(list: { _ in
            let items = rows.next().map { row in
                var item = PackageReceipt.Item(url: row.url, size: 1, requiresPrivileges: false)
                item.heldBack = row.heldBack
                return item
            }
            return PackageScan(receipts: [PackageReceipt(
                identifier: "org.example.pkg", version: nil, installDate: nil, volume: URL(filePath: "/"), items: items
            )])
        })

        #expect(await selected(in: library) { await $0.refresh() } == [Self.advisedAgainst])
    }

    @Test func iCloudDrive() async {
        let rows = Rows()
        let library = CloudLibrary(scan: { _, _, _ in
            CloudScan(files: rows.next().map { row in
                CloudFile(
                    url: row.url, name: row.url.lastPathComponent, container: "iCloud Drive", size: 1, modified: nil,
                    heldBack: row.heldBack
                )
            })
        })

        #expect(await selected(in: library) { await $0.refresh() } == [Self.advisedAgainst])
    }

    @Test func fileSearch() async {
        let rows = Rows()
        let library = FileSearchLibrary(run: { _, _ in
            FileSearchResults(files: rows.next().map { row in
                var file = FoundFile(
                    url: row.url, size: 1, length: 1, modificationDate: .distantPast, requiresPrivileges: false
                )
                file.heldBack = row.heldBack
                return file
            })
        }, exclusionsNow: { .none })
        library.criteria.name = "example"

        #expect(await selected(in: library) { await $0.search() } == [Self.advisedAgainst])
    }

    @Test func orphanedFiles() async throws {
        let made = try MadeUpDefaults()
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "SelectionAfterARescanTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            made.forget()
            try? FileManager.default.removeItem(at: folder)
        }
        let app = InstalledApp(
            url: folder.appending(path: "Atlas.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.atlas", name: "Atlas", teamIdentifier: nil
        )
        let apps = AppLibrary(
            defaults: made.defaults, releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "notes.json")),
            appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json")), home: folder,
            scanning: { _, _ in AppScan(apps: [app], unreadable: [], foldersLeftOut: []) }
        )
        await apps.load()
        let homebrew = HomebrewLibrary()
        await homebrew.loadKnownCasks(for: [])
        let rows = Rows()
        let library = OrphanLibrary(homebrew: homebrew) { _, _, _, _ in
            let items = rows.next().map { row in
                var item = OrphanItem(
                    url: row.url, kind: .caches, size: 1, modificationDate: nil, requiresPrivileges: false
                )
                item.heldBack = row.heldBack
                return item
            }
            let group = OrphanGroup(identifier: "org.example.gone", items: items)
            return (OrphanScan(groups: [group], unreadableLocations: []), InstalledTools())
        }

        #expect(await selected(in: library) { await $0.refresh(from: apps) } == [Self.advisedAgainst])
    }
}
