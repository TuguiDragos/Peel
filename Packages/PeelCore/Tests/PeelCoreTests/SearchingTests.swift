import Foundation
@testable import PeelCore
import Synchronization
import Testing

/// Each list filters on what its rows show. These check that the right things match, and that the wrong
/// ones don't: a filter that matches everything is as useless as one that matches nothing.
struct SearchingTests {
    private func duplicates(_ paths: String...) -> DuplicateGroup {
        DuplicateGroup(
            id: paths[0],
            files: paths.map {
                DuplicateFile(
                    url: URL(filePath: $0),
                    size: 10,
                    reclaimableSize: 10,
                    allocatedSize: 10,
                    identity: FileIdentity(stat())
                )
            }
        )
    }

    /// The row names only the first copy, but the group is all of them.
    @Test func findsADuplicateByAnyOfItsCopies() {
        let group = duplicates("/Users/x/Documents/Report.pdf", "/Users/x/Desktop/Report copy.pdf")

        #expect(group.matches("Report"))
        #expect(group.matches("copy"))
        #expect(group.matches("Desktop"))
        #expect(!group.matches("invoice"))
    }

    @Test func findsABuildFolderByItsProjectToolOrName() {
        let artifact = ProjectArtifact(
            url: URL(filePath: "/Users/x/Developer/Peel/node_modules"),
            project: URL(filePath: "/Users/x/Developer/Peel"),
            name: "node_modules",
            tool: "npm",
            size: 10,
            lastActivity: nil,
            hasGenericName: false,
            isEnvironment: false
        )

        #expect(artifact.matches("Peel"))
        #expect(artifact.matches("npm"))
        #expect(artifact.matches("node_mod"))
        #expect(!artifact.matches("DerivedData"))
    }

    @Test func findsAnICloudFileByWhatItsRowsShow() {
        let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
        let file = CloudFile(
            url: home.appending(path: "Library/Mobile Documents/com~apple~CloudDocs/Concerts/Muzica FARA NUME.mov"),
            name: "Muzica FARA NUME.mov",
            container: "iCloud Drive",
            size: 10,
            modified: nil
        )

        let list = CloudFolder.searchable([file], in: CloudStorage.folders(of: [file], home: home))
        for shown in ["muzica", "iCloud", "Concerts"] {
            #expect(list.matching(shown) == [file], "\(shown)")
        }
        for hidden in ["Mobile", "Library", "CloudDocs", "someone", "Users", "Drive Concerts", "Wallpaper"] {
            #expect(list.matching(hidden).isEmpty, "\(hidden)")
        }
    }

    @Test func findsIntelSoftwareByNameOrTheAppItSitsIn() {
        let finding = IntelFinding(
            url: URL(filePath: "/Applications/Photoshop.app/Contents/PlugIns/Widget.plugin"),
            kind: .plugin,
            name: "Widget.plugin",
            owner: "Photoshop",
            size: 10,
        )

        #expect(finding.matches("widget"))
        #expect(finding.matches("photoshop"))
        #expect(!finding.matches("Safari"))
    }

    @Test func ignoresCaseAndAccentsTheWayFinderDoes() {
        let file = CloudFile(
            url: URL(filePath: "/Users/x/Documents/Ședință.pages"),
            name: "Ședință.pages",
            container: "iCloud Drive",
            size: 10,
            modified: nil
        )

        let list = CloudFolder.searchable([file], in: [])
        #expect(list.matching("sedinta") == [file])
        #expect(list.matching("ȘEDINȚĂ") == [file])
    }

    @Test func anEmptyQueryKeepsEverything() {
        #expect(duplicates("/a/b.txt").matches(""))
        let file = CloudFile(url: URL(filePath: "/a"), name: "a", container: "c", size: 1, modified: nil)
        #expect(CloudFolder.searchable([file], in: []).matching("") == [file])
        #expect(IntelFinding(url: URL(filePath: "/a"), kind: .app, name: "a", owner: nil, size: 1).matches(""))
    }

    /// File Search is for finding what the user made. What an app keeps in a Library folder is listed last and
    /// never selected, and Duplicates skips those folders for the same reason.
    @Test func marksWhatAnAppKeepsForItself() {
        let appData = FileSearch.AppDataFolders(home: URL(filePath: "/Users/x", directoryHint: .isDirectory))

        #expect(appData.holds("/Users/x/Library/Application Support/Thing/data.db"))
        #expect(appData.holds("/Library/Application Support/Thing/data.db"))
        #expect(appData.holds("/System/Library/Fonts/Helvetica.ttc"))
        #expect(!appData.holds("/Users/x/Documents/Letter.pages"))
        #expect(!appData.holds("/Users/x/Librarything/notes.txt"))
    }

    /// A result list can be open for hours. A file written again under the same name is another file, and the
    /// row still shows what the old one was.
    @Test func movesNothingThatChangedSinceTheSearch() async throws {
        let directory = try TemporaryDirectory()
        let url = try directory.file("notes.txt", bytes: 1_000)
        let listed = FoundFile(
            url: url,
            size: 1_000,
            length: 1_000,
            modificationDate: .distantPast,
            requiresPrivileges: false,
            identity: FileIdentity.of(url)
        )
        try Data(repeating: 7, count: 2_000).write(to: url)
        let moved = Mutex<[URL]>([])
        let service = TrashService(
            environment: SearchEnvironment(homeDirectory: directory.url, rootDirectory: directory.url)
        ) { url in
            moved.withLock { $0.append(url) }
            return url
        }

        let result = await FileSearch.trash([listed], using: service)

        #expect(moved.withLock { $0 }.isEmpty)
        #expect(result.failures.map(\.reason) == [.changedSinceScan])
    }

    @Test func knowsAFileOnADiskMountedToBeReadOnly() async throws {
        let directory = try TemporaryDirectory()
        let disk = try await ScratchVolume(fileSystem: "APFS", mountedAt: directory.url.appending(path: "Disk"))
        let file = disk.url.appending(path: "Tool.dmg")
        try Data(count: 16).write(to: file)
        #expect(FileAccess.whyNobodyCanMove(file) == nil)

        try await disk.remount(at: disk.url, readOnly: true)

        #expect(FileAccess.whyNobodyCanMove(file) == .onAReadOnlyDisk)
        #expect(!FileAccess.requiresPrivilegesToRemove(file), "an administrator can't move it either")
        withExtendedLifetime(disk) {}
    }

    @Test func aFileOnADiskThatCanOnlyBeReadCannotBeSelected() throws {
        let directory = try TemporaryDirectory()
        let url = try directory.file("a.dmg")
        let file = FoundFile(
            url: url, size: 16, length: 16, modificationDate: .now, requiresPrivileges: false,
            identity: FileIdentity.of(url), whyNobodyCanMove: .onAReadOnlyDisk
        )
        var selection = SearchSelection()

        #expect(selection.update([url], was: [], now: [file]).isEmpty)
        #expect(selection.rows(showing: [file], recommended: []).selectable.isEmpty)
    }

    @Test func aFilePeelNoLongerRecommendsLeavesTheSelectionOnceASearchListsItAgain() {
        let found = { (name: String, heldBack: HoldBack?) in
            FoundFile(
                url: URL(filePath: "/org.example/\(name)"), size: 1, length: 1, modificationDate: .now,
                requiresPrivileges: false, heldBack: heldBack
            )
        }
        let before = [found("report", nil), found("wallet.dat", .isAWallet), found("left out", nil)]
        let now = [found("report", .openInAProgram), found("wallet.dat", .isAWallet)]
        var selection = SearchSelection()

        #expect(selection.update(Set(before.map(\.url)), was: before, now: before) == Set(before.map(\.url)))
        #expect(selection.update([before[0].url, before[1].url], was: before, now: now) == [before[1].url])
    }

    @Test func theListsSelectMenuReachesWhatIsKeptApart() throws {
        let directory = try TemporaryDirectory()
        let a = try directory.file("a.dmg")
        let c = try directory.file("c.dmg")
        let found = { (url: URL) in
            FoundFile(
                url: url, size: 16, length: 16, modificationDate: .now, requiresPrivileges: false,
                identity: FileIdentity.of(url)
            )
        }
        var selection = SearchSelection()
        var selected = selection.update([a], was: [], now: [found(a), found(c)])
        selected = selection.update(selected, was: [found(a), found(c)], now: [found(c)])

        let rows = selection.rows(showing: [found(c)], recommended: [c])

        #expect(rows.deselectingAll(in: selected.union([c])).isEmpty)
        #expect(rows.selectingRecommended(in: selected) == [a, c])
        selection.forgetUnselected([])
        #expect(selection.outside.isEmpty)
    }

    @Test func keepsWhatANewSearchLeavesOutSelectedApart() throws {
        let directory = try TemporaryDirectory()
        let a = try directory.file("a.dmg")
        let b = try directory.file("b.dmg")
        let c = try directory.file("c.dmg")
        let found = { (url: URL) in
            FoundFile(
                url: url, size: 16, length: 16, modificationDate: .now, requiresPrivileges: false,
                identity: FileIdentity.of(url)
            )
        }
        var selection = SearchSelection()

        var selected = selection.update([a, b], was: [], now: [found(a), found(b), found(c)])
        #expect(selected == [a, b])

        selected = selection.update(selected, was: [found(a), found(b), found(c)], now: [found(c)])
        #expect(selected == [a, b])
        #expect(Set(selection.outside.keys) == [a, b])

        try FileManager.default.removeItem(at: b)
        selected = selection.update(selected, was: [found(c)], now: [found(c)])
        #expect(selected == [a])

        selected = selection.deselectOutside(from: selected.union([c]))
        #expect(selected == [c])
        #expect(selection.outside.isEmpty)
    }
}
