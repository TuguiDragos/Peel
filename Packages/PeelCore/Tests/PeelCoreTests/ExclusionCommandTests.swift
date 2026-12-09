import ArgumentParser
import Foundation
@testable import PeelCommandLine
@testable import PeelCore
import Testing

/// Tests `peel exclusions`, which edits the same list the removal guard reads.
struct ExclusionCommandTests {
    private let editor = InstalledApp(
        url: URL(filePath: "/Applications/Editor.app", directoryHint: .isDirectory),
        bundleIdentifier: "com.example.editor",
        name: "Editor"
    )

    private func store(in directory: borrowing TemporaryDirectory) -> ExclusionStore {
        ExclusionStore(url: directory.url.appending(path: "Peel/exclusions.json"))
    }

    /// Parses `arguments` the way a shell passes them, so the flags and the work are tested together.
    private func command<Command: AsyncParsableCommand>(_ arguments: [String]) throws -> Command {
        try #require(try PeelCommand.parseAsRoot(arguments) as? Command)
    }

    private func add(_ arguments: [String], in store: ExclusionStore, among apps: [InstalledApp]? = nil) async throws {
        try await (command(["exclusions", "add"] + arguments) as ExclusionsCommand.AddCommand).run(in: store, among: apps)
    }

    private func remove(
        _ arguments: [String],
        in store: ExclusionStore,
        among apps: [InstalledApp]? = nil
    ) async throws {
        try await (command(["exclusions", "remove"] + arguments) as ExclusionsCommand.RemoveCommand).run(in: store, among: apps)
    }

    private func list(_ arguments: [String] = [], in store: ExclusionStore) async throws {
        try await (command(["exclusions", "list"] + arguments) as ExclusionsCommand.ListCommand).run(in: store)
    }

    private func saved(_ store: ExclusionStore) async -> Exclusions {
        await ExclusionStore(url: store.url).load()
    }

    @Test func addsAPathAndWritesItDown() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        let folder = try directory.directory("home/Documents/Keep")

        try await add([folder.path(percentEncoded: false)], in: store)

        #expect(await saved(store).paths == [folder])
        #expect(await saved(store).excludes(folder.appending(path: "inside.txt")))
    }

    @Test func aPathThroughALinkAndTheFolderAboveItKeepsTheFolderTheDiskFinds() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        let real = try directory.directory("home/Real")
        let inner = try directory.directory("home/Real/Inner")
        let link = directory.url.appending(path: "home/Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: inner)

        try await add([link.path(percentEncoded: false) + "/.."], in: store)

        #expect(await saved(store).excludes(real.appending(path: "inside.txt")))
        #expect(await !saved(store).excludes(directory.url.appending(path: "home/inside.txt")))
    }

    /// `--app Editor` reaches the same app every other command would, and the list keeps its identifier.
    @Test func addsAnAppByNameAndKeepsItsIdentifier() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)

        try await add(["--app", "Editor"], in: store, among: [editor])

        #expect(await saved(store).bundleIdentifiers == ["com.example.editor"])
        #expect(await saved(store).excludes(editor))
    }

    @Test func addsAndRemovesAnAppWithNoIdentifierByItsPlace() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        let plain = InstalledApp(
            url: try directory.directory("Applications/Plain Editor.app"), bundleIdentifier: nil, name: "Plain Editor"
        )

        try await add(["--app", "Plain Editor"], in: store, among: [plain])

        #expect(await saved(store).bundleIdentifiers.isEmpty)
        #expect(await saved(store).excludes(plain))
        try await remove(["--app", "Plain Editor"], in: store, among: [plain])
        #expect(await saved(store).isEmpty)
    }

    @Test func refusesAnAppItCannotFind() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)

        await #expect(throws: AppLookup.Failure.notFound("Missing")) {
            try await add(["--app", "Missing"], in: store, among: [editor])
        }
        #expect(await saved(store).isEmpty)
    }

    @Test func removesAPath() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        let folder = try directory.directory("home/Documents/Keep")
        try await add([folder.path(percentEncoded: false)], in: store)

        try await remove([folder.path(percentEncoded: false)], in: store)

        #expect(await saved(store).isEmpty)
    }

    @Test func saysWhatItKeepsOutAsTheRulesDo() {
        let list = ExclusionsCommand.configuration.discussion
        let add = ExclusionsCommand.AddCommand.configuration.discussion
        #expect(list.contains("an excluded app is still listed"), "an excluded app shows in peel apps")
        #expect(add.hasPrefix("The startup disk, a folder at its top, your home folder, or its Library is refused"))
        #expect(Exclusions.isTooBroad(URL(filePath: "/")) && Exclusions.isTooBroad(URL(filePath: "/Users")))
        #expect(!Exclusions.isTooBroad(URL(filePath: "/Volumes/Backup")), "a disk other than the startup disk was called refused")
    }

    /// One place is one exclusion however it is written: a file the app saved, the same path in capitals, never
    /// added twice and taken off by any of its spellings.
    @Test func treatsEverySpellingOfAPathAsOne() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        let note = try directory.file("home/Documents/note.txt")
        #expect(await store.change { $0 = Exclusions(paths: [note]) } == .saved(Exclusions(paths: [note])))

        try await add([note.path(percentEncoded: false).uppercased()], in: store)
        #expect(await saved(store).paths.count == 1)

        try await remove([note.path(percentEncoded: false)], in: store)
        #expect(await saved(store).isEmpty)
    }

    /// An app that is not installed stays in the list, so it can be removed by the identifier saved there.
    @Test func removesAnAppThatIsNoLongerInstalled() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        try await add(["--app", "Editor"], in: store, among: [editor])

        try await remove(["--app", "com.example.editor"], in: store, among: [])

        #expect(await saved(store).isEmpty)
    }

    @Test func removesAnAppByNameWhileItIsStillInstalled() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        try await add(["--app", "Editor"], in: store, among: [editor])

        try await remove(["--app", "Editor"], in: store, among: [editor])

        #expect(await saved(store).isEmpty)
    }

    /// A path and an app in one command are two removals: taking the path off the list must not keep the app,
    /// named as the user knows it, from being looked up and taken off too.
    @Test func removesAnAppByNameAlongWithAPath() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        let folder = try directory.directory("Projects").path(percentEncoded: false)
        try await add([folder, "--app", "Editor"], in: store, among: [editor])

        try await remove([folder, "--app", "Editor"], in: store, among: [editor])

        #expect(await saved(store).isEmpty, "the app stayed excluded while the command said it was not")
    }

    @Test func saysAPathIsNotThereYetAndNamesOnlyWhatWentOn() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        let kept = try directory.directory("home/Keep")
        let missing = directory.url.appending(path: "home/Later")
        try await add([kept.path(percentEncoded: false)], in: store)
        let collected = Output.Collected()

        try await Output.$collected.withValue(collected) {
            try await add([kept.path(percentEncoded: false), missing.path(percentEncoded: false)], in: store)
        }

        #expect(collected.output.contains("/home/Later alone."))
        #expect(!collected.output.contains("/home/Keep"))
        #expect(collected.notes.contains("Later isn't there yet. Peel will leave it alone once it is."))
    }

    @Test func listSaysHowManyEntriesItCouldNotRead() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("Peel/exclusions.json", contents: Data(#"{"bundleIdentifiers":[7],"paths":[]}"#.utf8))
        let collected = Output.Collected()

        try await Output.$collected.withValue(collected) {
            try await list(in: ExclusionStore(url: file))
        }

        #expect(collected.notes.contains("Peel couldn't read 1 entry in its exclusions file, so what it names isn't left alone. The file is kept aside as it is the next time the list changes."))
    }

    @Test func namesTheFolderThatLeavesAPathAlone() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        let kept = try directory.directory("home/Keep")
        try await add([kept.path(percentEncoded: false)], in: store)

        let failure = await #expect(throws: CommandFailure.self) {
            try await remove([kept.appending(path: "notes.txt").path(percentEncoded: false)], in: store)
        }

        #expect(failure?.description.contains("inside \(Output.plain(Output.path(kept)))") == true)
    }

    @Test func addsAnAppWithTwoCopiesByItsIdentifier() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        let copy = InstalledApp(
            url: URL(filePath: "/Users/me/Applications/Editor.app", directoryHint: .isDirectory),
            bundleIdentifier: "com.example.editor",
            name: "Editor"
        )

        try await add(["--app", "com.example.editor"], in: store, among: [editor, copy])

        #expect(await saved(store).bundleIdentifiers == ["com.example.editor"])
    }

    @Test func saysWhatCameOffAndWhatWasNotOnTheList() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        let kept = try directory.directory("home/Keep").path(percentEncoded: false)
        let other = directory.url.appending(path: "home/Other").path(percentEncoded: false)
        try await add([kept], in: store)
        let collected = Output.Collected()

        try await Output.$collected.withValue(collected) {
            try await remove([kept, other], in: store)
        }

        #expect(await saved(store).isEmpty)
        #expect(collected.output.contains("/home/Keep like anything else again."))
        #expect(collected.notes.contains("Peel wasn't leaving"))
        #expect(collected.notes.contains("/home/Other alone."))
    }

    @Test func takesAnIdentifierOffTheListHoweverItIsCapitalized() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        try await add(["--app", "com.example.editor"], in: store, among: [editor])

        try await remove(["--app", "COM.example.EDITOR"], in: store, among: [])

        #expect(await saved(store).isEmpty)
    }

    @Test func refusesToRemoveWhatWasNotThere() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)

        await #expect(throws: CommandFailure.self) {
            try await remove(["/Users/me/nothing"], in: store)
        }
    }

    /// While the saved list cannot be read, every subcommand refuses, and the file is never written over: it
    /// holds what the user chose.
    @Test func refusesEveryChangeWhileTheListCannotBeRead() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        try directory.file("Peel/exclusions.json", contents: Data("not json".utf8))

        let added = await #expect(throws: CommandFailure.self) {
            try await add(["/Users/me/thing"], in: store)
        }
        await #expect(throws: CommandFailure.self) {
            try await remove(["/Users/me/thing"], in: store)
        }
        let failure = await #expect(throws: CommandFailure.self) {
            try await list(in: store)
        }
        #expect(added?.description.hasSuffix(" The file's contents aren't in a form Peel can read.") == true)
        #expect(failure?.description.contains("won't change it") == false, "nobody asked for a change")
        #expect(failure?.description.contains("Start Over") == true)
        #expect(failure?.description.hasSuffix(" The file's contents aren't in a form Peel can read.") == true)
        #expect(try Data(contentsOf: store.url) == Data("not json".utf8))
    }

    @Test(.permissionsHold) func saysSoWhenItCannotWrite() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Peel")
        let store = store(in: directory)
        try directory.setPermissions(0o500, of: folder)
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: folder.path(percentEncoded: false)
            )
        }

        let failure = await #expect(throws: CommandFailure.self) {
            try await add(["/Users/me/thing"], in: store)
        }
        #expect(failure?.description.contains("nothing changed. macOS answered: ") == true)
    }

    /// The listing has one row per item, paths before apps, each path written in full without a trailing slash.
    @Test func writesARowPerItemItLeavesAlone() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)
        try await add(["/Users/me/Documents/Keep/", "/Users/me/a.txt", "--app", "Editor"], in: store, among: [editor])

        let rows = ExclusionsCommand.ListCommand.rows(for: await saved(store))

        #expect(rows == [
            ["path", "/Users/me/Documents/Keep"],
            ["path", "/Users/me/a.txt"],
            ["app", "com.example.editor"],
        ])
    }

    @Test func leavingNothingAloneIsASentenceAndAnEmptyList() async throws {
        let directory = try TemporaryDirectory()
        let store = store(in: directory)

        #expect(ExclusionsCommand.ListCommand.rows(for: .none).isEmpty)
        try await list(in: store)
        try await list(["--json"], in: store)
        #expect(await saved(store).isEmpty)
    }

    /// Excluding a whole disk, a home folder, or a Library would leave every tool with nothing to show.
    @Test func refusesWhatIsTooBroadBeforeItRuns() throws {
        for path in ["/", "/Applications", "/Library", "/Users", NSHomeDirectory(), NSHomeDirectory() + "/Library"] {
            #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(["exclusions", "add", path]) }
        }
        #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(["exclusions", "add"]) }
        #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(["exclusions", "remove"]) }
        #expect(try PeelCommand.parseAsRoot(["exclusions", "add", NSHomeDirectory() + "/Documents/Keep"]) is ExclusionsCommand.AddCommand)
    }

    @Test func refusesAnEmptyPathRatherThanTakeTheFolderItRunsFrom() {
        for arguments in [
            ["exclusions", "add", ""], ["exclusions", "remove", "Keep", ""], ["projects", ""], ["duplicates", ""],
        ] {
            let error = #expect(throws: (any Error).self) { try PeelCommand.parseAsRoot(arguments) }
            #expect(error.map(PeelCommand.message(for:)) == "A path can't be empty. Write . for the current folder.")
        }
    }
}
