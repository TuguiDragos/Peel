import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct StartOverTests {
    private static let lists: [String: @Sendable (URL) async -> StartOver] = [
        "exclusions.json": { await ExclusionStore(url: $0).startOver() },
        "app-folders.json": { await AppFolders(url: $0).startOver() },
        "orphan-owners.json": { await OrphanOwners(url: $0).startOver() },
        "teams.json": { await TeamRegistry(url: $0).startOver() },
        "removals.json": { await RemovalLog(url: $0).startOver() },
        "refusals.json": { await RefusalLog(url: $0).startOver() },
        "homebrew-deletions.json": { await HomebrewDeletionLog(url: $0).startOver() },
    ]

    @MainActor
    @Test(.serialized, .permissionsHold, arguments: lists.keys.sorted())
    func waitsForItsLockAwayFromTheMainActor(_ list: String) async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file(list, contents: Data("[]".utf8))
        try directory.setPermissions(0, of: file)
        let startOver = try #require(Self.lists[list])
        let lock = open(file.path(percentEncoded: false) + ".lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        #expect(flock(lock, LOCK_EX) == 0)
        let mainActor = Mutex((hadATurn: false, hadOneInTime: false))
        Thread {
            let deadline = Date.now.addingTimeInterval(20)
            while !mainActor.withLock(\.hadATurn), Date.now < deadline { usleep(10_000) }
            mainActor.withLock { $0.hadOneInTime = $0.hadATurn }
            flock(lock, LOCK_UN)
            close(lock)
        }.start()

        let startingOver = Task { await startOver(file) }
        Task { mainActor.withLock { $0.hadATurn = true } }

        #expect(await startingOver.value == .started)
        #expect(mainActor.withLock { $0.hadOneInTime }, "the window waited for the lock")
    }
}
