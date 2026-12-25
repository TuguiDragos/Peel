import Foundation
@testable import Peel
@testable import PeelCore
import Testing

@MainActor
struct ExclusionsStoreTests {
    @Test func startingOverAListItCanReadKeepsSayingWhatCouldNotBeSaved() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let path = folder.path(percentEncoded: false)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
            try? FileManager.default.removeItem(at: folder)
        }
        let exclusions = ExclusionsStore(store: ExclusionStore(url: folder.appending(path: "exclusions.json")))
        _ = await exclusions.add(paths: [URL(filePath: "/Users/x/Kept")])
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: path)
        _ = await exclusions.add(paths: [URL(filePath: "/Users/x/Unsaved")])
        let refusedWrite = SystemError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)
        #expect(exclusions.couldNotSave && exclusions.whyNotSaved == .failed(refusedWrite))

        let answer = await exclusions.startOver()

        #expect(answer == .notNeeded)
        #expect(exclusions.couldNotSave, "a change still unsaved was no longer said")
        #expect(exclusions.whyNotSaved == .failed(refusedWrite))
        #expect(exclusions.exclusions.paths.count == 2)
    }

    @Test func aFolderTooBroadToExcludeIsHandedBackHoweverItIsReached() async throws {
        let (folder, exclusions) = try Self.madeUp()
        defer { try? FileManager.default.removeItem(at: folder) }
        let link = folder.appending(path: "All"), kept = folder.appending(path: "Kept", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: URL(filePath: "/Applications"))

        let tooBroad = await exclusions.add(paths: [URL(filePath: "/Users"), link, kept])

        #expect(tooBroad == [URL(filePath: "/Users"), link])
        #expect(exclusions.exclusions.lists(kept) && exclusions.exclusions.paths.count == 1)
    }

    @Test func includingAnItemTakesOffWhatExcludesItAndNothingAroundIt() async throws {
        let (folder, exclusions) = try Self.madeUp()
        defer { try? FileManager.default.removeItem(at: folder) }
        let real = folder.appending(path: "Real", directoryHint: .isDirectory), link = folder.appending(path: "Link")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        _ = await exclusions.add(paths: [real.appending(path: "Work"), real.appending(path: "Notes")])
        await exclusions.add(bundleIdentifier: "org.example.tide")

        #expect(await exclusions.include(link.appending(path: "Work"), app: nil), "the link kept it on the list")
        #expect(!exclusions.exclusions.lists(real.appending(path: "Work")))
        #expect(await !exclusions.include(real.appending(path: "Notes/today.txt"), app: nil))
        #expect(exclusions.exclusions.lists(real.appending(path: "Notes")))
        #expect(await exclusions.include(URL(filePath: "/Applications/Tide.app"), app: "org.example.tide"))
        #expect(exclusions.exclusions.bundleIdentifiers.isEmpty)
    }

    @Test(.untilItIsAHang) func theListLearnsWhatASilentDiskAnswersLate() async throws {
        let (folder, _) = try Self.madeUp()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "exclusions.json"), disk = "/Volumes/Silent \(UUID().uuidString)"
        let report = URL(filePath: disk + "/Projects/report.txt")
        try JSONEncoder().encode(Exclusions(paths: [URL(filePath: disk + "/Work")])).write(to: file)
        let answer = DispatchSemaphore(value: 0)
        let exclusions = ExclusionsStore(store: ExclusionStore(url: file) { list in
            await list.followingLinks(within: 0.2) { path in
                guard path.hasPrefix(disk) else { return nil }
                answer.wait()
                answer.signal()
                return path == disk + "/Work" ? "Projects" : nil
            }
        })
        let following = Task { await exclusions.followSilentDisks() }
        defer { following.cancel() }
        await exclusions.load()
        #expect(!exclusions.exclusions.excludes(report))

        answer.signal()

        try await until("the list knows where the link leads") { exclusions.exclusions.excludes(report) }
    }

    private static func madeUp() throws -> (folder: URL, exclusions: ExclusionsStore) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (folder, ExclusionsStore(store: ExclusionStore(url: folder.appending(path: "exclusions.json"))))
    }
}
