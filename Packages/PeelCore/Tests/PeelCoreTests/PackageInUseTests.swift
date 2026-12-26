import Foundation
@testable import PeelCore
import Testing

@Suite struct PackageInUseTests {
    @Test func namesTheModelsAToolsFormulaLeavesInTheHome() throws {
        let directory = try TemporaryDirectory()
        let cellar = directory.url.appending(path: "Cellar", directoryHint: .isDirectory)
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let root = directory.url.appending(path: "root", directoryHint: .isDirectory)
        let found = { (name: String) in
            PackageInUse.of(formula: name, cellar: cellar, home: home, root: root, brew: "brew").dataFolders
                .map { $0.pathComponents.suffix(2).joined(separator: "/") }
        }
        #expect(found("ollama").isEmpty)

        try directory.file("home/.ollama/models/blobs/sha256-1a2b")

        #expect(found("ollama") == [".ollama/models"])
        #expect(found("other").isEmpty)
    }

    @Test func namesWhatRunsFromAFormulaAndTheJobThatStartsIt() throws {
        let directory = try TemporaryDirectory()
        let cellar = directory.url.appending(path: "Cellar", directoryHint: .isDirectory)
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let root = directory.url.appending(path: "root", directoryHint: .isDirectory)
        func found(_ name: String, brew: String = "brew") -> PackageInUse {
            PackageInUse.of(formula: name, cellar: cellar, home: home, root: root, brew: brew)
        }

        #expect(found("tool@1").isEmpty)
        let process = try directory.runningProgram("Cellar/tool@1/1.0/bin/toold")
        defer { process.terminate() }
        #expect(found("tool@1").programs == ["toold"])
        #expect(found("tool@1").stopCommand == nil)
        #expect(found("other").isEmpty)

        try directory.file("root/Library/LaunchDaemons/homebrew.mxcl.tool@1.plist")
        #expect(found("tool@1").stopCommand == "sudo brew services stop tool@1")
        #expect(found("tool@1", brew: "/opt/brew/bin/brew").stopCommand == "sudo /opt/brew/bin/brew services stop tool@1")
        try directory.file("home/Library/LaunchAgents/homebrew.mxcl.tool@1.plist")
        #expect(found("tool@1").stopCommand == "brew services stop tool@1")
        #expect(found("other").isEmpty)
        try directory.file("home/Library/LaunchAgents/homebrew.mxcl.tool;id.plist")
        #expect(found("tool;id").stopCommand == "brew services stop 'tool;id'")
    }

    /// Homebrew 6.0.22 and later calls the job `sh.brew.<formula>`, a formula can choose a name of its own, and
    /// `brew services run` leaves no file in the Library.
    @Test func knowsTheJobOfAFormulaByEachNameHomebrewGivesIt() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let root = directory.url.appending(path: "root", directoryHint: .isDirectory)
        func stopCommand(_ name: String, loaded: Set<String> = []) -> String? {
            PackageInUse.of(
                formula: name, cellar: directory.url.appending(path: "Cellar", directoryHint: .isDirectory),
                home: home, root: root, brew: "brew", loaded: loaded
            ).stopCommand
        }
        try directory.file("Cellar/tool/1.0/org.example.toold.plist")
        try directory.file("Cellar/other/1.0/share/org.example.sample.plist")
        try directory.file("home/Library/LaunchAgents/org.example.sample.plist")
        #expect(stopCommand("tool") == nil)
        #expect(stopCommand("other", loaded: ["org.example.toold", "sh.brew.tool"]) == nil)

        #expect(stopCommand("tool", loaded: ["org.example.toold"]) == "brew services stop tool")
        try directory.file("root/Library/LaunchDaemons/sh.brew.tool.plist")
        #expect(stopCommand("tool") == "sudo brew services stop tool")
        try directory.file("home/Library/LaunchAgents/org.example.toold.plist")
        #expect(stopCommand("tool") == "brew services stop tool")
        #expect(stopCommand("other") == nil)
    }

    @Test func namesWhatRunsFromAnythingACaskPlaces() async throws {
        let directory = try TemporaryDirectory()
        let root = directory.url.path(percentEncoded: false)
        let json = """
            {"formulae": [], "casks": [
              {"token": "tool", "installed": "1.0", "version": "1.0", "artifacts": [{"binary": ["toolc"]}]},
              {"token": "atlas", "installed": "1.0", "version": "1.0", "artifacts": [
                {"suite": ["Atlas"], "target": "\(root)/Applications/Atlas"},
                {"artifact": ["jdk"], "target": "\(root)/Library/jdk"}]}]}
            """
        let casks = try #require(Homebrew.parseInstalled(
            Data(json.utf8), caskroom: directory.url.appending(path: "Caskroom", directoryHint: .isDirectory)
        ))
        let app = "Applications/Atlas/Atlas.app/Contents/MacOS"
        let running = try directory.runningPrograms([
            "\(app)/Atlas", "\(app)/crash_handler", "Applications/Atlas/bin/atlasc", "Library/jdk/bin/javac",
            "Applications/Tide/bin/tidec", "Caskroom/tool/1.0/toolc",
        ])
        defer { running.forEach { $0.terminate() } }
        let programs = { (name: String, quitting: Set<pid_t>) async throws in
            await PackageInUse.of(cask: try #require(casks.first { $0.name == name }), quitting: quitting).programs
        }

        #expect(try await programs("tool", []) == ["toolc"])
        #expect(try await programs("atlas", []) == ["Atlas", "atlasc", "crash_handler", "javac"])
        #expect(try await programs("atlas", [running[0].processIdentifier]) == ["atlasc", "javac"])
    }

    @Test func namesWhatAFormulaKeepsInVarAndEtcUnderItsName() throws {
        let directory = try TemporaryDirectory()
        let prefix = directory.url.appending(path: "prefix", directoryHint: .isDirectory)
        let data = try directory.file("prefix/var/tool@1/base/1/PG_VERSION").deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let settings = try directory.file("prefix/etc/tool@1/tool.conf").deletingLastPathComponent()
        try directory.file("prefix/var/tool/base/PG_VERSION")
        try directory.directory("prefix/Cellar")
        func found(_ name: String) -> PackageInUse {
            PackageInUse.of(
                formula: name, cellar: prefix.appending(path: "Cellar"), home: directory.url, root: directory.url,
                brew: "brew"
            )
        }

        #expect(found("tool@1").dataFolders.map(\.lastPathComponent) == ["tool@1", "tool@1"])
        #expect(found("tool@1").dataFolders.map { PathPattern.comparablePath(of: $0) }
            == [data, settings].map { PathPattern.comparablePath(of: $0) })
        #expect(found("other").dataFolders.isEmpty)
    }
}
