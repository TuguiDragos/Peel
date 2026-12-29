import Darwin
import Foundation
@testable import PeelCore
import Testing

struct FolderHomebrewDeletesTests {
    /// A folder as Homebrew leaves one: what is in it arrived just before Homebrew wrote down when it installed the
    /// cask, and the folder itself, which an upgrade fills again, long before.
    private struct Installed {
        let folder: URL
        let cask: HomebrewPackage

        init(
            in directory: borrowing TemporaryDirectory, at place: String = "Applications/Tide 5.1",
            receipt: String? = #"{"time": 1790000000}"#
        ) throws {
            folder = try directory.directory(place)
            for path in ["Tide.app/Contents/MacOS/Tide", "Patterns/Life/Glider.rle", "ReadMe.html"] {
                try directory.file("\(place)/\(path)")
            }
            let inside = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
            for case let item as URL in inside { try Self.date(item, 1_790_000_000.6) }
            try Self.date(folder, 1_780_000_000)
            if let receipt {
                try directory.file("brew/Caskroom/tide/.metadata/INSTALL_RECEIPT.json", contents: Data(receipt.utf8))
            }
            cask = HomebrewPackage(name: "tide", kind: .cask, installedVersion: "5.1")
                .placing(suites: [folder.path(percentEncoded: false)], takingAway: [])
                .kept(inCaskroom: directory.url.appending(path: "brew/Caskroom", directoryHint: .isDirectory))
        }

        /// Says that `item` arrived in its folder, and last changed, at `time`.
        static func date(_ item: URL, _ time: TimeInterval) throws {
            let path = item.path(percentEncoded: false)
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: time)], ofItemAtPath: path
            )
            var asked = attrlist()
            asked.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
            asked.commonattr = attrgroup_t(ATTR_CMN_ADDEDTIME)
            var arrived = timespec(tv_sec: Int(time), tv_nsec: Int(time.truncatingRemainder(dividingBy: 1) * 1e9))
            try #require(setattrlist(path, &asked, &arrived, MemoryLayout<timespec>.size, UInt32(FSOPT_NOFOLLOW)) == 0)
        }

        func add(_ path: String) throws {
            let file = folder.appending(path: path)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try Data("made".utf8).write(to: file)
        }

        func found() async -> [FolderHomebrewDeletes] {
            await FolderHomebrewDeletes.of([HomebrewPackage(name: "other", kind: .cask), cask])
        }
    }

    @Test func aFolderAsHomebrewInstalledItIsNotNamed() async throws {
        let directory = try TemporaryDirectory()
        let installed = try Installed(in: directory)
        #expect(await installed.found().isEmpty)

        try installed.add(".DS_Store")
        try installed.add("Tide.app/Contents/Resources/update.txt")
        #expect(await installed.found().isEmpty, "the app or a file of Finder counted as something of the person's")
    }

    @Test func whatWasAddedOrChangedSinceIsNamedOnce() async throws {
        let directory = try TemporaryDirectory()
        let installed = try Installed(in: directory)
        try installed.add("Patterns/My drawing.rle")
        try installed.add("projects/first/main.txt")
        try installed.add("projects/second/main.txt")
        let old = try directory.file("old/notes.txt")
        try Installed.date(old, 1_700_000_000)
        try FileManager.default.moveItem(at: old, to: installed.folder.appending(path: "Patterns/Life/notes.txt"))
        try FileManager.default.createSymbolicLink(
            at: installed.folder.appending(path: "linked"), withDestinationURL: directory.url
        )
        let readMe = try FileHandle(forWritingTo: installed.folder.appending(path: "ReadMe.html"))
        try readMe.write(contentsOf: Data("changed".utf8))
        try readMe.close()

        #expect(await installed.found() == [FolderHomebrewDeletes(
            folder: installed.folder,
            added: ["linked", "Patterns/Life/notes.txt", "Patterns/My drawing.rle", "projects", "ReadMe.html"]
        )])
    }

    /// Flutter writes its cache there each time it runs.
    @Test func aToolsFolderAmongHomebrewsOwnIsNotNamed() async throws {
        let directory = try TemporaryDirectory()
        let installed = try Installed(in: directory, at: "brew/share/tide")
        try installed.add("bin/cache/engine.stamp")
        #expect(await installed.found().isEmpty)

        let unread = try Installed(in: directory, at: "brew/share/tide", receipt: "not json")
        #expect(await unread.found().isEmpty)
    }

    @Test(arguments: [nil, "not json", "{}", #"{"time": 99999999999}"#])
    func withoutTheTimeOfTheInstallNothingInItIsVouchedFor(_ receipt: String?) async throws {
        let directory = try TemporaryDirectory()
        let installed = try Installed(in: directory, receipt: receipt)

        #expect(await installed.found() == [FolderHomebrewDeletes(folder: installed.folder, added: nil)])
    }

    @Test(.permissionsHold) func aFolderThatCannotBeReadWholeIsNotTakenForUnchanged() async throws {
        let directory = try TemporaryDirectory()
        let installed = try Installed(in: directory)
        let late = await FolderHomebrewDeletes.of([installed.cask], within: 0.1) { _, _, isGivenUp in
            while !isGivenUp() { usleep(1_000) }
            return []
        }
        #expect(late.map(\.added) == [nil])

        try directory.setPermissions(0, of: "Applications/Tide 5.1/Patterns")
        defer { try? directory.setPermissions(0o755, of: "Applications/Tide 5.1/Patterns") }
        #expect(await installed.found().map(\.added) == [nil])
    }

    /// Moved to another Mac, a folder arrives with everything in it.
    @Test func aFolderThatArrivedWithAllItHoldsIsNotTakenForAdded() async throws {
        let directory = try TemporaryDirectory()
        let installed = try Installed(in: directory)
        for name in try FileManager.default.contentsOfDirectory(atPath: installed.folder.path(percentEncoded: false)) {
            try Installed.date(installed.folder.appending(path: name), 1_795_000_000)
        }

        #expect(await installed.found().map(\.added) == [nil])
    }

    @Test func thePackageAndTheAppInTheFolderBothNameIt() async throws {
        let directory = try TemporaryDirectory()
        let installed = try Installed(in: directory)
        try installed.add("Patterns/My drawing.rle")
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url
        )
        let app = InstalledApp(
            url: installed.folder.appending(path: "Tide.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.tide", name: "Tide"
        )
        let folder = FolderHomebrewDeletes(folder: installed.folder, added: ["Patterns/My drawing.rle"])

        let left = await LeftByHomebrew.of(installed.cask, apps: [app], environment: environment)
        let plan = await Uninstallation.prepare(
            app, installedApps: [app], casks: [installed.cask], environment: environment
        )
        #expect(left.folders == [folder])
        #expect(plan.foldersHomebrewDeletes == [folder])
    }

    @Test func aCaskWithNoFolderOrWhoseFolderIsGoneNamesNone() async throws {
        let directory = try TemporaryDirectory()
        let gone = try Installed(in: directory).cask.placing(suites: ["/Applications/org.example.gone"], takingAway: [])

        #expect(await FolderHomebrewDeletes.of([gone, HomebrewPackage(name: "tide", kind: .formula)]).isEmpty)
    }
}
