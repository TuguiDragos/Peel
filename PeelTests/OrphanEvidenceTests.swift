import Foundation
@testable import Peel
@testable import PeelCore
import Synchronization
import Testing

@MainActor
struct OrphanEvidenceTests {
    /// Listed before Homebrew answers, files its casks tie to an installed app would show and then go.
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
}
