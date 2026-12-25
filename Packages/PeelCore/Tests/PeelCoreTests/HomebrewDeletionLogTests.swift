import Foundation
@testable import PeelCore
import Testing

struct HomebrewDeletionLogTests {
    @Test func keepsWhatEachCommandDeletedNewestFirst() async throws {
        let directory = try TemporaryDirectory()
        let log = HomebrewDeletionLog(url: directory.url.appending(path: "homebrew-deletions.json"))

        #expect(await log.load().records == [])
        #expect(await log.add(.uninstall, package: "wget", finished: true, output: "Uninstalling wget") == nil)
        #expect(await log.add(.cleanup, package: nil, finished: false, output: "Error: no space") == nil)

        let records = try #require(await log.load().records)
        #expect(records.map(\.command) == ["cleanup", "uninstall"])
        #expect(records.map(\.package) == [nil, "wget"])
        #expect(records.map(\.finished) == [false, true])
        #expect(records.last?.output == "Uninstalling wget")
    }

    @Test func keepsTheEndOfALongOutput() async throws {
        let directory = try TemporaryDirectory()
        let log = HomebrewDeletionLog(url: directory.url.appending(path: "homebrew-deletions.json"))
        let output = String(repeating: "Removing a file\n", count: 10_000) + "Removed 10,000 files"

        await log.add(.everyDownload, package: nil, finished: true, output: output)

        let kept = try #require(await log.load().records?.first?.output)
        #expect(kept.utf8.count <= HomebrewDeletionLog.maximumOutput)
        #expect(kept.hasSuffix("Removed 10,000 files"))
    }

    @Test func neverWritesOverAFileItCannotRead() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "homebrew-deletions.json")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let log = HomebrewDeletionLog(url: url)

        #expect(await log.load().records == nil)
        #expect(await log.add(.uninstall, package: "wget", finished: true, output: "") != nil)
        #expect(url.hasDirectoryPath || (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true)
    }

    @Test func setsADamagedFileAsideAndKeepsItsReadableRows() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "homebrew-deletions.json")
        let log = HomebrewDeletionLog(url: url)
        await log.add(.uninstall, package: "wget", finished: true, output: "")
        var rows = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [Any])
        rows.append(["not": "a row"])
        try JSONSerialization.data(withJSONObject: rows).write(to: url)

        let (records, problem) = await log.load()

        #expect(records?.map(\.package) == ["wget"])
        guard case .damaged = problem else { Issue.record("not set aside: \(String(describing: problem))"); return }
    }

    @Test(arguments: [false, true])
    func anEntryWrittenTwiceIsListedOnce(besideABrokenRow: Bool) async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "homebrew-deletions.json")
        let written = HomebrewDeletionLog(url: url)
        await written.add(.uninstall, package: "jq", finished: true, output: "")
        await written.add(.uninstall, package: "wget", finished: true, output: "")
        let rows = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [Any])
        let broken: [Any] = besideABrokenRow ? [["not": "a row"]] : []
        try JSONSerialization.data(withJSONObject: rows + rows + broken).write(to: url)

        let records = await HomebrewDeletionLog(url: url).load().records

        #expect(records?.map(\.package) == ["wget", "jq"])
    }

    @Test func forgetsOnlyTheEntriesNamed() async throws {
        let directory = try TemporaryDirectory()
        let log = HomebrewDeletionLog(url: directory.url.appending(path: "homebrew-deletions.json"))
        await log.add(.uninstall, package: "wget", finished: true, output: "")
        await log.add(.uninstall, package: "jq", finished: true, output: "")
        let wget = try #require(await log.load().records?.first { $0.package == "wget" })

        #expect(await log.forget([wget.id]))

        #expect(await log.load().records?.map(\.package) == ["jq"])
    }

    @Test func startsOverBesideAFileItCannotRead() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "homebrew-deletions.json")
        let path = url.path(percentEncoded: false)
        try Data("not a list".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path) }
        let log = HomebrewDeletionLog(url: url)
        #expect(await log.load().records == nil)
        #expect(await !log.forget([UUID()]))

        #expect(await log.startOver() == .started)

        #expect(await log.load().records == [])
        #expect(await log.add(.cleanup, package: nil, finished: true, output: "") == nil)
    }

    @Test func liesBesideHistory() {
        let folder = URL(filePath: "/Users/me/Library/Application Support/Peel", directoryHint: .isDirectory)

        #expect(HomebrewDeletionLog.url(beside: folder.appending(path: "removals.json")).path
            == folder.appending(path: "homebrew-deletions.json").path)
        #expect(RemovalHistory.homebrewDeletionsURL.lastPathComponent == "homebrew-deletions.json")
    }

    @Test func keepsTheFileWithinWhatItsReaderTakes() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "homebrew-deletions.json")
        let log = HomebrewDeletionLog(url: url, maximumRecords: 1_000, readLimit: 256 * 1_024)
        let output = String(repeating: "x", count: HomebrewDeletionLog.maximumOutput)
        for name in (1...10).map({ "package\($0)" }) {
            await log.add(.uninstall, package: name, finished: true, output: output)
        }
        let reader = HomebrewDeletionLog(url: url, maximumRecords: 1_000, readLimit: 256 * 1_024)

        let records = try #require(await reader.load().records)

        #expect(records.first?.package == "package10")
        #expect(records.count < 10)
        #expect(try Data(contentsOf: url).count <= 256 * 1_024)
    }

    @Test func dropsTheOldestPastItsCap() async throws {
        let directory = try TemporaryDirectory()
        let log = HomebrewDeletionLog(url: directory.url.appending(path: "homebrew-deletions.json"), maximumRecords: 2)
        for name in ["a", "b", "c"] {
            await log.add(.uninstall, package: name, finished: true, output: "")
        }

        #expect(await log.load().records?.map(\.package) == ["c", "b"])
    }
}
