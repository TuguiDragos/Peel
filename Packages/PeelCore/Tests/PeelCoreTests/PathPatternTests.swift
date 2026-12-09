import Foundation
@testable import PeelCore
import Testing

struct PathPatternTests {
    @Test func aComparablePathIsWorkedOutFromItsNamesAlone() {
        let missing = "folders/org.example.missing-\(UUID().uuidString)/item"

        #expect(PathPattern.comparablePath(of: URL(filePath: "/private/var/\(missing)")) == "/var/\(missing)")
        #expect(PathPattern.comparablePath(of: URL(filePath: "/var/\(missing)")) == "/var/\(missing)")
        #expect(PathPattern.comparablePath(of: URL(filePath: "/private/tmp")) == "/tmp")
        #expect(PathPattern.comparablePath(of: URL(filePath: "/Users/me/a/../b/./c/", directoryHint: .isDirectory))
            == "/Users/me/b/c")
        #expect(PathPattern.comparablePath(of: URL(filePath: "/private/variable")) == "/private/variable")
        #expect(PathPattern.comparablePath(of: URL(filePath: "/Users//Shared")) == "/Users/Shared")
        #expect(PathPattern.comparablePath(of: URL(filePath: "/Users/Shared//../x")) == "/Users/x")
        let base = URL(filePath: "/Users/Shared/", directoryHint: .isDirectory)
        #expect(PathPattern.comparablePath(of: URL(filePath: "sub/../x", relativeTo: base)) == "/Users/Shared/x")
    }

    @Test func resolvesPlainPathsAgainstTheHomeItIsGiven() throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Caches/tool/file", bytes: 16)

        #expect(PathPattern.expand("Library/Caches/tool", home: directory.url, from: .peel).count == 1)
        #expect(PathPattern.expand("~/Library/Caches/tool", home: directory.url, from: .peel).count == 1)
        #expect(PathPattern.expand("Library/Caches/missing", home: directory.url, from: .peel).isEmpty)
    }

    /// A pattern that ends in `/` matches folders only, and each comes back named as the entry itself, without the
    /// slash, so a link among them is a link and not the folder it leads to.
    @Test func aPatternEndingInASlashMatchesFoldersByTheirOwnNames() throws {
        let directory = try TemporaryDirectory()
        let web = try directory.directory(".virtualenvs/web")
        try directory.file(".virtualenvs/postactivate")
        let elsewhere = try directory.directory("Volumes/Fast/env")
        let link = directory.url.appending(path: ".virtualenvs/fast")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: elsewhere)

        let matches = PathPattern.expand(".virtualenvs/*/", home: directory.url, from: .peel).map { $0.path(percentEncoded: false) }

        #expect(Set(matches) == Set([web, link].map(PathPattern.comparablePath(of:))))
        #expect(
            PathPattern.expand(".virtualenvs/web/", home: directory.url, from: .peel).map { $0.path(percentEncoded: false) } == [
                PathPattern.comparablePath(of: web)
            ]
        )
    }

    @Test func expandsWildcardsIntoEveryFolderThatExists() throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Library/Caches/Google/AndroidStudio2026.1")
        try directory.directory("Library/Caches/Google/AndroidStudio2026.2")
        try directory.directory("Library/Caches/Google/Chrome")

        let matches = PathPattern.expand("Library/Caches/Google/AndroidStudio*", home: directory.url, from: .peel)
        #expect(matches.map(\.lastPathComponent).sorted() == ["AndroidStudio2026.1", "AndroidStudio2026.2"])
    }

    /// A cask's pattern stops where `glob` does, keeping the paths found by then, and Peel's own finds every match.
    @Test func onlyACasksPatternStopsAtGlobsLimit() throws {
        let directory = try TemporaryDirectory()
        for index in 0..<300 {
            try directory.directory("Library/Caches/tool/run-\(index)")
        }

        let limited = PathPattern.expand("Library/Caches/tool/run-*", home: directory.url, from: .cask)
        let whole = PathPattern.expand("Library/Caches/tool/run-*", home: directory.url, from: .peel)

        #expect(limited.count == 128)
        #expect(Set(limited).count == limited.count)
        #expect(whole.count == 300)
    }

    @Test func aPathWrittenInOtherCapitalsComesBackAsTheDiskWritesIt() throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/LaunchAgents/com.example.agent.plist")
        try directory.directory("Library/Caches/ExampleApp")
        let versions = try directory.directory("Library/Frameworks/Example.framework/Versions/A").deletingLastPathComponent()
        try FileManager.default.createSymbolicLink(
            atPath: versions.appending(path: "Current").path(percentEncoded: false), withDestinationPath: "A"
        )
        let found = { (pattern: String, source: PathPattern.Source) in
            PathPattern.expand(pattern, home: directory.url, from: source)
                .map { $0.pathComponents.suffix(3).joined(separator: "/") }
        }

        #expect(found("~/Library/LaunchAgents/com.Example.Agent.plist", .cask) == ["Library/LaunchAgents/com.example.agent.plist"])
        #expect(found("~/library/caches/Example*", .cask) == ["Library/Caches/ExampleApp"])
        #expect(found("library/caches/exampleapp", .peel) == ["Library/Caches/ExampleApp"])
        #expect(found("~/Library/Frameworks/example.framework/versions/current", .cask) == ["Example.framework/Versions/Current"])
    }

    @Test func aNameFoundWithoutOpeningIsTheKernelsName() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("Images/Disk.dmg", bytes: 16)
        let link = directory.url.appending(path: "Images/link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        let places = [
            file, link, URL(filePath: file.path(percentEncoded: false).uppercased()), directory.url,
            URL(filePath: "/tmp"), URL(filePath: "/System/Volumes/Data/Users"), URL(filePath: "/Users"),
        ]

        for place in places {
            #expect(
                PathPattern.canonicalWithoutOpening(place).path(percentEncoded: false)
                    == PathPattern.canonical(place).path(percentEncoded: false)
            )
        }
        let absent = directory.url.appending(path: "Images/absent.dmg")
        #expect(PathPattern.canonicalWithoutOpening(absent) == absent)
    }

    /// A bracket in a real name is not a character class: `App [Beta]` has to find itself.
    @Test func findsAFolderWhoseNameHoldsABracket() throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Library/Caches/App [Beta]")

        #expect(PathPattern.expand("Library/Caches/App [Beta]", home: directory.url, from: .peel).map(\.lastPathComponent) == ["App [Beta]"])
    }
}
