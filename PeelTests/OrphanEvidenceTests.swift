import Foundation
@testable import Peel
@testable import PeelCore
import Synchronization
import Testing

@MainActor
struct OrphanEvidenceTests {
    @Test func thePageScansOnceHomebrewWasAskedAndWithWhatItKnows() async throws {
        let root = FileManager.default.temporaryDirectory.appending(
            path: "OrphanEvidenceTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        let contents = root.appending(path: "home/Applications/Tide.app/Contents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.tide", "CFBundlePackageType": "APPL"],
            format: .xml, options: 0
        ).write(to: contents.appending(path: "Info.plist"))
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let apps = AppLibrary(
            defaults: made.defaults, releaseNotesStore: ReleaseNotesStore(url: root.appending(path: "notes.json")),
            appFolders: AppFolders(url: root.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: root.appending(path: "apps.json")),
            home: root.appending(path: "home", directoryHint: .isDirectory)
        )
        let brew = try StandInBrew(
            info: #"echo '{"formulae":[],"casks":[{"token":"tide","installed":"1.0","version":"1.0","artifacts":[]}]}'"#
        )
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary(exclusions: { .none }, defaults: made.defaults)
        let given = Mutex<[[String]]>([])
        let orphans = OrphanLibrary(homebrew: homebrew) { _, casks, _, _ in
            given.withLock { $0.append(casks.map(\.name)) }
            return (OrphanScan(groups: [], unreadableLocations: []), InstalledTools())
        }

        await apps.load()
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        #expect(!apps.apps.isEmpty && !orphans.canScan(apps))
        await orphans.refresh(from: apps)
        #expect(orphans.scan == nil && given.withLock { $0.isEmpty })

        await homebrew.loadKnownCasks(for: [])
        #expect(orphans.canScan(apps))
        await orphans.refresh(from: apps)
        #expect(given.withLock { $0 } == [["tide"]])
        #expect(orphans.scannedAgainst == orphans.basis(of: apps))
    }

    @Test func aGroupLeavesTheListOnceWhatItBelongsToCanBeRead() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "PeelTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let app = InstalledApp(
            url: folder.appending(path: "Tide.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.tide", name: "Tide"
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
        let saved = OrphanOwners(url: folder.appending(path: "orphan-owners.json"))
        #expect(saved.give("org.example.gone", to: .app("org.example.tide")) == .saved)
        let whole = try Data(contentsOf: saved.url)
        try Data("{".utf8).write(to: saved.url)
        let orphans = OrphanLibrary(homebrew: homebrew, owners: saved) { _, _, owners, _ in
            let gone = OrphanGroup(identifier: "org.example.gone", items: [])
            return (OrphanScan(groups: owners.isEmpty ? [gone] : [], unreadableLocations: []), InstalledTools())
        }
        await orphans.refresh(from: apps)
        #expect(orphans.owners == nil && orphans.scan?.groups.count == 1)
        #expect(orphans.ownersNotSaved(nil) == "Peel cannot read its list of the orphaned files you said belong to an app or a tool, so it lists them all until it can or you start the list over in Settings > Exclusions.")

        try whole.write(to: saved.url)
        await orphans.readOwnersAgainIfUnread(from: apps)

        #expect(orphans.owners?.count == 1 && orphans.scan?.groups.isEmpty == true)
    }
}
