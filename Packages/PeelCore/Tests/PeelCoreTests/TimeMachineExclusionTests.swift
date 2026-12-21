import Foundation
@testable import PeelCore
import Testing

struct TimeMachineExclusionTests {
    private typealias Standing = TimeMachineExclusion.Standing

    /// What the folders read once they read as `expected`, or last: macOS writes each change of the mark again from
    /// another thread a moment later, so a second read can still show the earlier state.
    private func settled(_ expected: [URL: Standing]) async throws -> [URL: Standing] {
        var seen: [URL: Standing] = [:]
        _ = try await holds(within: waitLimit, pause: .milliseconds(20)) {
            seen = Dictionary(uniqueKeysWithValues: expected.keys.map { ($0, TimeMachineExclusion.standing(of: $0)) })
            return seen == expected
        }
        return seen
    }

    /// What each folder reads as, what its parent reads as, and whether the mark is still on the disk, so a failure
    /// says which of them kept the old state.
    private func state(of urls: [URL]) -> String {
        urls.map { url in
            let mark = getxattr(url.path(percentEncoded: false), "com.apple.metadata:com_apple_backup_excludeItem", nil, 0, 0, 0)
            let parent = TimeMachineExclusion.standing(of: url.deletingLastPathComponent())
            return "\(url.lastPathComponent): \(TimeMachineExclusion.standing(of: url)), parent \(parent), mark \(mark >= 0)"
        }.joined(separator: "; ")
    }

    @Test func namesTheAccountThatOwnsAFolderThatRefusedTheMark() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("app/node_modules")

        #expect(TimeMachineExclusion.refusal(of: folder, user: getuid() + 1) == .ownedByAnotherAccount(NSUserName()))
        #expect(TimeMachineExclusion.refusal(of: folder) == .refused)
    }

    /// The mark is an attribute on the folder, so it goes on and comes off without administrator rights. The
    /// temporary folder works for this test: `tmutil isexcluded "$TMPDIR"` prints `[Excluded]`, yet
    /// `CSBackupIsItemExcluded` answers false for a folder inside it.
    @Test func marksAFolderAndTakesTheMarkOffAgain() async throws {
        let directory = try TemporaryDirectory()
        let modules = try directory.directory("app/node_modules")
        let build = try directory.directory("app/.build")
        let inner = try directory.directory("app/.build/inner")

        #expect(TimeMachineExclusion.standing(of: modules) == .included)
        #expect(TimeMachineExclusion.setExcluded(true, [modules, build]).isEmpty, "a folder refused the mark")
        let marked: [URL: Standing] = [modules: .markedByPeel, build: .markedByPeel]
        #expect(try await settled(marked) == marked, "\(state(of: [modules, build]))")

        #expect(TimeMachineExclusion.setExcluded(false, [modules]).isEmpty)
        // A folder inside an excluded folder is excluded from above, not by a mark of its own.
        let half: [URL: Standing] = [modules: .included, build: .markedByPeel, inner: .excludedFromAbove]
        #expect(try await settled(half) == half, "\(state(of: [modules, build]))")

        #expect(TimeMachineExclusion.setExcluded(false, [build]).isEmpty)
        let cleared: [URL: Standing] = [modules: .included, build: .included, inner: .included]
        #expect(try await settled(cleared) == cleared, "\(state(of: [modules, build]))")
    }

    @Test func knowsTheMarkPeelPutFromATools() async throws {
        let directory = try TemporaryDirectory()
        let modules = try directory.directory("app/node_modules")
        let venv = try directory.directory("app/.venv")
        // What Poetry writes on each environment it makes.
        let mark = try PropertyListSerialization.data(fromPropertyList: "com.apple.backupd", format: .binary, options: 0)
        let name = "com.apple.metadata:com_apple_backup_excludeItem"
        let path = venv.path(percentEncoded: false)
        #expect(mark.withUnsafeBytes { setxattr(path, name, $0.baseAddress, $0.count, 0, 0) } == 0)

        #expect(TimeMachineExclusion.setExcluded(true, [modules]).isEmpty)
        let marked: [URL: Standing] = [modules: .markedByPeel, venv: .excludedItself]
        #expect(try await settled(marked) == marked, "\(state(of: [modules, venv]))")

        #expect(TimeMachineExclusion.setExcluded(false, [modules]).isEmpty)
        let cleared: [URL: Standing] = [modules: .included, venv: .excludedItself]
        #expect(try await settled(cleared) == cleared, "\(state(of: [modules, venv]))")
    }

    @Test func aReadingGivesWayToWhatPeelDidToAMarkSinceItBeganOrRightBefore() {
        let modules = URL(filePath: "/Users/me/Code/app/node_modules", directoryHint: .isDirectory)
        let venv = URL(filePath: "/Users/me/Code/app/.venv", directoryHint: .isDirectory)
        let gone = URL(filePath: "/Users/me/Code/app/dist", directoryHint: .isDirectory)
        let click = ContinuousClock.now
        var changes = TimeMachineExclusion.OwnChanges()
        changes.add(.markedByPeel, to: [modules, gone], at: click)

        let before: [URL: Standing] = [modules: .included, venv: .excludedItself]
        let clicked: [URL: Standing] = [modules: .markedByPeel, venv: .excludedItself]
        #expect(changes.corrected(before, readFrom: click - .seconds(30)) == clicked)
        #expect(changes.corrected(before, readFrom: click + .milliseconds(700)) == clicked)

        let second = click + .seconds(1)
        changes.add(.included, to: [modules], at: second)
        #expect(changes.corrected([modules: .excludedItself], readFrom: second) == [modules: .included])
        let later = second + TimeMachineExclusion.OwnChanges.settling
        #expect(changes.corrected([modules: .excludedItself], readFrom: later) == [modules: .excludedItself])
    }

    @Test func answersWithoutComplainingForAnEmptyListOrAMissingFolder() async throws {
        let directory = try TemporaryDirectory()
        let missing = directory.url.appending(path: "nothing-here")

        #expect(await TimeMachineExclusion.standings(of: []).isEmpty)
        #expect(TimeMachineExclusion.setExcluded(true, []).isEmpty)
        #expect(TimeMachineExclusion.setExcluded(true, [missing]) == [missing: .refused], "a folder that is not there took the mark")
        #expect(await TimeMachineExclusion.standings(of: [missing]) == [missing: .included])
    }

    @Test func triesEveryFolderEvenAfterOneRefuses() async throws {
        let directory = try TemporaryDirectory()
        let missing = directory.url.appending(path: "nothing-here")
        let real = try directory.directory("app/node_modules")

        #expect(TimeMachineExclusion.setExcluded(true, [missing, real]) == [missing: .refused])
        #expect(try await settled([real: .markedByPeel]) == [real: .markedByPeel])
        _ = TimeMachineExclusion.setExcluded(false, [real])
    }
}
