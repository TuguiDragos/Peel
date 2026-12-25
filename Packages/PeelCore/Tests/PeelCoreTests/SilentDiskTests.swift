import Foundation
@testable import PeelCore
import Synchronization
import Testing

/// A disk that stopped answering, as a network disk does, with links leading to it or on it: whoever asks about
/// something on it waits until `answer()`.
private final class SilentDisk: Sendable {
    let folder = URL(filePath: "/Volumes/Silent \(UUID().uuidString)", directoryHint: .notDirectory)
    private let links = Mutex<[String: String]>([:])
    private let asked = Mutex(0)
    private let answers = DispatchSemaphore(value: 0)

    /// How many times somebody began to follow a path on it.
    var timesAsked: Int { asked.withLock { $0 } }

    func isLinked(from url: URL, to place: String) {
        let target = folder.appending(path: place).path(percentEncoded: false)
        links.withLock { $0[url.path(percentEncoded: false)] = target }
    }

    var reader: @Sendable (_ path: String) -> String? {
        { [self] path in
            let disk = folder.path(percentEncoded: false)
            if path.hasPrefix(disk) {
                if path == disk { asked.withLock { $0 += 1 } }
                answers.wait()
                answers.signal()
            }
            return links.withLock { $0[path] }
        }
    }

    func answer() {
        answers.signal()
    }
}

struct SilentDiskTests {
    private let home = URL(filePath: "/Users/someone-\(UUID().uuidString)", directoryHint: .isDirectory)

    /// The list as it comes from its file.
    private func saved(_ urls: [URL]) throws -> Exclusions {
        try JSONDecoder().decode(Exclusions.self, from: JSONEncoder().encode(Exclusions(paths: Set(urls))))
    }

    @Test func aListIsKnownThoughADiskOnItDoesNotAnswer() async throws {
        let disk = SilentDisk()
        defer { disk.answer() }
        let work = disk.folder.appending(path: "Work"), notes = home.appending(path: "Notes")

        let list = try await saved([work, notes]).followingLinks(within: 0.2, reading: disk.reader)

        #expect(list.excludes(work.appending(path: "report.txt")))
        #expect(list.excludes(notes.appending(path: "today.txt")))
        #expect(!list.excludes(home.appending(path: "Other")))
    }

    @Test func aLinkToADiskThatDoesNotAnswerStillNamesThePlaceItLeadsTo() async throws {
        let disk = SilentDisk()
        defer { disk.answer() }
        let work = home.appending(path: "Work")
        disk.isLinked(from: work, to: "Projects")

        let list = try await saved([work]).followingLinks(within: 0.2, reading: disk.reader)

        #expect(list.excludes(work.appending(path: "report.txt")))
        #expect(list.excludes(disk.folder.appending(path: "Projects/report.txt")))
        #expect(!list.excludes(disk.folder.appending(path: "Other")))
    }

    @Test func aDiskThatDidNotAnswerIsNotWaitedForAgainUntilItDoes() async throws {
        let disk = SilentDisk()
        let work = disk.folder.appending(path: "Work")
        let list = try saved([work])
        _ = await list.followingLinks(within: 0.2, reading: disk.reader)
        let asked = disk.timesAsked

        // It would wait for an hour if it asked again.
        let again = await list.followingLinks(within: 3_600, reading: disk.reader)
        #expect(again.excludes(work))
        #expect(disk.timesAsked == asked)

        disk.answer()
        try await until("the disk is asked again", asking: {
            _ = await list.followingLinks(within: 3_600, reading: disk.reader)
            return disk.timesAsked > asked
        })
    }

    @Test func changingTheListAsksNothingAboutTheOtherPaths() async throws {
        let disk = SilentDisk()
        defer { disk.answer() }
        let work = home.appending(path: "Work"), notes = home.appending(path: "Notes")
        disk.isLinked(from: work, to: "Projects")
        var list = try await saved([work]).followingLinks(within: 0.2, reading: disk.reader)

        list.add([notes])
        #expect(list.lists(work) && list.lists(notes))
        list.remove([notes])

        #expect(list.paths == [work.standardized])
        #expect(list.excludes(disk.folder.appending(path: "Projects/report.txt")), "the link was asked about again")
    }

    @Test func aMoveIsJudgedByWhatTheListAlreadyKnows() async throws {
        let directory = try TemporaryDirectory()
        let disk = SilentDisk()
        defer { disk.answer() }
        let work = directory.url.appending(path: "Work"), notes = directory.url.appending(path: "Notes")
        disk.isLinked(from: work, to: "Projects")
        let given = try await saved([work]).followingLinks(within: 0.2, reading: disk.reader)
        _ = await ExclusionStore(url: ExclusionStore.url(inHome: directory.url)).change { $0.add([work, notes]) }
        let judge = SavedExclusions(given: given, environment: SearchEnvironment(
            homeDirectory: directory.url, rootDirectory: directory.url
        ))

        #expect(judge.refusal(of: notes.appending(path: "today.txt")) == .excluded)
        #expect(judge.refusal(of: disk.folder.appending(path: "Projects/report.txt")) == .excluded)
    }

    @Test func aListLearnsWhatASilentDiskAnswersSince() async throws {
        let disk = SilentDisk()
        let work = disk.folder.appending(path: "Work"), report = disk.folder.appending(path: "Projects/report.txt")
        disk.isLinked(from: work, to: "Projects")
        let list = try await saved([work]).followingLinks(within: 0.2, reading: disk.reader)
        #expect(!list.withLateAnswers().excludes(report))

        disk.answer()

        try await until("the list knows where the link leads") { list.withLateAnswers().excludes(report) }
        #expect(list.withLateAnswers().excludes(work.appending(path: "report.txt")))
        #expect(!list.withLateAnswers().excludes(disk.folder.appending(path: "Other")))
    }

    @Test func aMoveKnowsWhatASilentDiskAnsweredSince() async throws {
        let directory = try TemporaryDirectory()
        let disk = SilentDisk()
        let work = disk.folder.appending(path: "Work"), report = disk.folder.appending(path: "Projects/report.txt")
        disk.isLinked(from: work, to: "Projects")
        let given = try await saved([work]).followingLinks(within: 0.2, reading: disk.reader)
        let judge = SavedExclusions(given: given, environment: SearchEnvironment(
            homeDirectory: directory.url, rootDirectory: directory.url
        ))
        #expect(judge.refusal(of: report) == nil)

        disk.answer()

        try await until("the move is judged by what the disk said") { judge.refusal(of: report) == .excluded }
    }

    /// A page is drawn on the main thread, where a question to a disk that does not answer freezes the window.
    @Test func nothingDrawnAsksADiskAboutAnItem() throws {
        let asks = /\.excludes(?:\((?!bundleIdentifier:)|\))|\(excluding:|isTooBroad\((?!byName:)|requiresPrivilegesTo/
        let root = LineLengthTests.repository.path(percentEncoded: false)
        let plans: Set = ["Peel/Model/RemovalPlan.swift", "Peel/Model/ResetPlan.swift"]
        let found = try LineLengthTests.swiftFiles().compactMap { file -> String? in
            let name = String(file.path(percentEncoded: false).dropFirst(root.count))
            guard name.hasPrefix("Peel/Views/") || plans.contains(name) else { return nil }
            return try String(contentsOf: file, encoding: .utf8).contains(asks) ? name : nil
        }
        // The question before Remove Peel asks about the folder of Peel, on the disk of the home folder.
        #expect(found == ["Peel/Views/Settings/SettingsView.swift"])
    }
}
