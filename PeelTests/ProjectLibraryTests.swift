import Foundation
@testable import Peel
@testable import PeelCore
import Synchronization
import Testing

@MainActor
struct ProjectLibraryTests {
    @Test func scansAgainOnlyOnceItsLastScanIsOld() async throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let root = FileManager.default.temporaryDirectory.appending(
            path: "ProjectLibraryTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        try project("app", in: root)
        made.defaults.set([root.path(percentEncoded: false)], forKey: "projectFolders")
        let library = ProjectLibrary(defaults: made.defaults)

        await library.refreshUnlessScanned(within: .seconds(3_600))
        try project("tool", in: root)
        await library.refreshUnlessScanned(within: .seconds(3_600))
        let soon = library.groups?.map(\.name)
        await library.refreshUnlessScanned(within: .zero)

        #expect(soon == ["app"])
        #expect(library.groups?.map(\.name).sorted() == ["app", "tool"])
    }

    @Test func addsAFolderOnceWhenItIsAddedTwiceAtOnce() async throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let root = FileManager.default.temporaryDirectory.appending(
            path: "ProjectLibraryTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        try project("app", in: root)
        let library = ProjectLibrary(defaults: made.defaults)

        async let first: Void = library.add([root])
        async let second: Void = library.add([root])
        _ = await (first, second)

        #expect(library.folders == [root])
    }

    @Test func aMarkBeingWrittenShowsWhatWasClickedAndTakesNoOtherClick() async throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let root = FileManager.default.temporaryDirectory.appending(
            path: "ProjectLibraryTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        try project("app", in: root)
        made.defaults.set([root.path(percentEncoded: false)], forKey: "projectFolders")
        let (held, release) = AsyncStream.makeStream(of: Void.self)
        let library = ProjectLibrary(defaults: made.defaults) { _, _ in
            for await _ in held { break }
            return [:]
        }
        await library.refresh()
        let group = try #require(library.groups?.first)
        #expect(!library.isExcludedFromBackups(group))

        let change = Task { await library.setExcludedFromBackups(true, in: group) }
        try await until("the change of the mark starts", yielding: true) { library.isChangingBackups(of: group) }

        #expect(library.isExcludedFromBackups(group))
        #expect(!library.canMarkForBackups(group))
        release.yield()
        release.finish()
        await change.value
        #expect(library.isExcludedFromBackups(group))
        #expect(!library.isChangingBackups(of: group))
        #expect(library.canMarkForBackups(group))
    }

    @Test func aClickMadeWhileAScanReadsTheMarksStays() async throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let root = FileManager.default.temporaryDirectory.appending(
            path: "ProjectLibraryTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        try project("app", in: root)
        made.defaults.set([root.path(percentEncoded: false)], forKey: "projectFolders")
        let (held, release) = AsyncStream.makeStream(of: Void.self)
        let readings = Mutex(0)
        let library = ProjectLibrary(defaults: made.defaults, readingBackupMarks: { folders in
            let read = await TimeMachineExclusion.standings(of: folders)
            if readings.withLock({ $0 += 1; return $0 }) == 2 {
                for await _ in held { break }
            }
            return read
        })
        await library.refresh()
        let group = try #require(library.groups?.first)
        let rescan = Task { await library.refresh() }
        try await until("the second scan has read the marks", yielding: true) { readings.withLock { $0 } == 2 }

        await library.setExcludedFromBackups(true, in: group)
        #expect(library.isExcludedFromBackups(group))
        release.finish()
        await rescan.value

        #expect(library.isExcludedFromBackups(group))
    }

    @Test func aScanThatStillSeesAMarkRightAfterAClickLeavesTheSwitchAsItWasClicked() async throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let root = FileManager.default.temporaryDirectory.appending(
            path: "ProjectLibraryTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: root) }
        try project("app", in: root)
        made.defaults.set([root.path(percentEncoded: false)], forKey: "projectFolders")
        // macOS writes each change once more from another thread, at a moment no test can choose.
        let seen = Mutex(TimeMachineExclusion.Standing.markedByPeel)
        let time = Mutex(ContinuousClock.now)
        let library = ProjectLibrary(
            defaults: made.defaults, markingForBackups: { _, _ in [:] },
            readingBackupMarks: { folders in
                let standing = seen.withLock { $0 }
                return Dictionary(folders.map { ($0, standing) }, uniquingKeysWith: { first, _ in first })
            },
            now: { time.withLock { $0 } }
        )
        await library.refresh()
        let group = try #require(library.groups?.first)
        #expect(library.isExcludedFromBackups(group))

        await library.setExcludedFromBackups(false, in: group)
        seen.withLock { $0 = .excludedItself }
        await library.refresh()
        #expect(!library.isExcludedFromBackups(group))

        time.withLock { $0 += TimeMachineExclusion.OwnChanges.settling }
        await library.refresh()
        #expect(library.isExcludedFromBackups(group), "a mark still there once macOS has settled was set by somebody else")
    }

    @Test func saysHowMuchOfWhatItFoundPeelRecommends() {
        func artifact(_ name: String, size: Int64, isEnvironment: Bool = false) -> ProjectArtifact {
            let project = URL(filePath: "/Users/me/Code/app", directoryHint: .isDirectory)
            return ProjectArtifact(
                url: project.appending(path: name), project: project, name: name, tool: "npm", size: size,
                lastActivity: .now.addingTimeInterval(-60 * 60 * 24 * 60), hasGenericName: false,
                isEnvironment: isEnvironment
            )
        }
        func group(_ artifacts: [ProjectArtifact]) -> ProjectGroup {
            ProjectGroup(project: artifacts[0].project, name: "app", artifacts: artifacts)
        }
        let words = { (groups: [ProjectGroup]) in ProjectLibrary.summary(of: groups).map { String($0.characters) } }
        let built = artifact("node_modules", size: 6_000_000_000)
        let installed = artifact(".venv", size: 89_000_000_000, isEnvironment: true)

        let total = SizeTotal(known: 95_000_000_000, isComplete: true).text
        let recommended = SizeTotal(known: 6_000_000_000, isComplete: true).text
        #expect(words([group([built, installed])]) == String(AttributedString(
            localized: "\(total) in ^[\(1) project](inflect: true), \(recommended) of it recommended."
        ).characters))
        let onlyInstalled = SizeTotal(known: 89_000_000_000, isComplete: true).text
        #expect(words([group([installed])]) == String(AttributedString(
            localized: "\(onlyInstalled) in ^[\(1) project](inflect: true), none of it recommended."
        ).characters))
        #expect(words([group([built])]) == String(AttributedString(
            localized: "\(recommended) in ^[\(1) project](inflect: true)."
        ).characters), "all of it recommended")
        #expect(words([]) == nil)
    }

    private func project(_ name: String, in root: URL) throws {
        let folder = root.appending(path: "\(name)/node_modules/left-pad", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: root.appending(path: "\(name)/package.json"))
        try Data("{}".utf8).write(to: root.appending(path: "\(name)/package-lock.json"))
        try Data("//".utf8).write(to: folder.appending(path: "index.js"))
    }
}
