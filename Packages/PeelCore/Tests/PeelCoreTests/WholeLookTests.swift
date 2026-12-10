import Darwin
import Foundation
@testable import PeelCore
@testable import PeelPrivileged
import Synchronization
import Testing

/// A folder too full for a look inside, which a move the person asked for in the app looks through whole once.
struct WholeLookTests {
    private struct Refused: Error {
        let refusal: GuardRefusal
    }

    /// `name` in the made-up home's Caches, holding a folder of more entries than a look reads.
    private func tooFull(
        in directory: borrowing TemporaryDirectory, named name: String = "net.example.client", also: [String] = []
    ) throws -> URL {
        let big = try directory.directory("home/Library/Caches/\(name)/big")
        let path = big.path(percentEncoded: false)
        for number in 0...FolderEntries.lookLimit {
            let descriptor = open(path + "/\(number)", O_CREAT | O_WRONLY | O_EXCL, 0o644)
            if descriptor >= 0 { close(descriptor) }
        }
        for inner in also { try directory.directory("home/Library/Caches/\(name)/big/\(inner)") }
        return big.deletingLastPathComponent()
    }

    /// A service whose move asks the guard again, as the move of a real item does at its rename.
    private func service(in directory: borrowing TemporaryDirectory) throws -> TrashService {
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let trash = try directory.directory("home/.Trash")
        return TrashService(environment: environment) { url in
            if let refusal = RemovalGuard(environment: environment).refusal(of: url) { throw Refused(refusal: refusal) }
            let destination = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
    }

    @Test(.fillsAFolderPastALimit) func aMoveInTheAppLooksThroughAFolderTooFullAndMovesIt() async throws {
        let directory = try TemporaryDirectory()
        let folder = try tooFull(in: directory)
        let service = try service(in: directory)

        let count = MoveCount()
        let moved = await MoveCount.$current.withValue(count) { await service.trash([folder]) }

        #expect(moved.failures.isEmpty, "\(moved.failures.map(\.reason))")
        #expect(moved.trashed.map(\.originalURL) == [folder])
        // The folder inside and its files, each once, however many looks of the guard read them.
        #expect(count.lookedAt == FolderEntries.lookLimit + 2)
        #expect(!count.isLooking)
    }

    @Test(.fillsAFolderPastALimit) func aMoveStoppedInItsFirstLookStillLooksThroughTheNext() async throws {
        let directory = try TemporaryDirectory()
        let first = try tooFull(in: directory, named: "net.example.first")
        let second = try tooFull(in: directory, named: "net.example.second")
        let service = try service(in: directory)
        let count = MoveCount()
        // Stop is pressed once the first look has begun, from a thread of its own, as the bar's click comes.
        let pressing = Thread {
            let deadline = Date.now.addingTimeInterval(60)
            while !count.isLooking, Date.now < deadline { usleep(100) }
            count.stopLooking()
        }
        pressing.start()

        let moved = await MoveCount.$current.withValue(count) { await service.trash([first, second]) }

        #expect(moved.failures.map(\.url) == [first])
        #expect(moved.failures.map(\.reason) == [.guarded(.tooManyToLookThrough)])
        #expect(moved.trashed.map(\.originalURL) == [second])
        #expect(first.isThere)
    }

    @Test func aStopStopsOnlyTheLookItWasPressedIn() async {
        let count = MoveCount()
        count.stopLooking()

        let before = await count.whileLooking { count.isStopped }
        let stopped = await count.whileLooking {
            count.addLooked(3)
            count.stopLooking()
            return count.isStopped
        }
        let after = await count.whileLooking { (count.isStopped, count.lookedAt) }

        #expect(!before)
        #expect(stopped)
        #expect(!after.0)
        #expect(after.1 == 0)
        #expect(!count.isLooking)
    }

    @Test func aLookStoppedOnceStillRemembersWhatItFindsAfter() throws {
        let directory = try TemporaryDirectory()
        let read = try directory.directory("read")
        let found = try directory.directory("found")
        let stopping = Switch()
        let look = ProtectedData.WholeLook(stoppingWhen: { stopping.isOn })

        stopping.isOn = true
        #expect(look.read(read.path(percentEncoded: false), followingLinks: false) { _, _ in true } == .tooMany)
        stopping.isOn = false
        var asked = 0
        for _ in 0..<2 {
            _ = look.remembered("probe", in: found.path(percentEncoded: false)) {
                asked += 1
                return true
            }
        }

        #expect(asked == 1)
    }

    @Test func aNameIsReadFromItsRecordAndNoFurther() throws {
        // A record as short as `readdir` gives one, ending where the readable memory ends.
        let page = Int(getpagesize())
        let pages = try #require(mmap(nil, 2 * page, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0))
        try #require(pages != MAP_FAILED)
        defer { munmap(pages, 2 * page) }
        try #require(mprotect(pages + page, page, PROT_NONE) == 0)
        let name = Array("alpha".utf8)
        let nameOffset = try #require(MemoryLayout<dirent>.offset(of: \.d_name))
        let lengthOffset = try #require(MemoryLayout<dirent>.offset(of: \.d_namlen))
        let typeOffset = try #require(MemoryLayout<dirent>.offset(of: \.d_type))
        let record = pages + page - ((nameOffset + name.count + 8) & ~7)
        record.storeBytes(of: UInt16(name.count), toByteOffset: lengthOffset, as: UInt16.self)
        record.storeBytes(of: UInt8(DT_REG), toByteOffset: typeOffset, as: UInt8.self)
        (record + nameOffset).copyMemory(from: name, byteCount: name.count)

        let read = ProtectedData.WholeLook.nameAndType(of: record.assumingMemoryBound(to: dirent.self))

        #expect(read?.name == "alpha")
        #expect(read?.type == DT_REG)
    }

    @Test(.fillsAFolderPastALimit) func theHelperReadsAFolderTooFullWholeOnlyUnderAWholeLook() throws {
        let directory = try TemporaryDirectory()
        let big = try directory.directory("root/Library/Caches/org.example.big/big")
        let path = big.path(percentEncoded: false)
        for number in 0...FolderEntries.lookLimit {
            let descriptor = open(path + "/\(number)", O_CREAT | O_WRONLY | O_EXCL, 0o644)
            if descriptor >= 0 { close(descriptor) }
        }
        let root = directory.url.path(percentEncoded: false)
        let policy = PrivilegedPathPolicy(
            homeDirectory: root + "home", systemLocations: [root + "root/Library/Caches"], applicationLocations: [],
            restoreLocations: [], linkLocations: [], manifestLocations: [], trustedOwner: getuid()
        )
        let item = big.deletingLastPathComponent().path(percentEncoded: false)

        #expect(policy.open(item).map(\.name) == .failure(.irreplaceable))
        let look = ProtectedData.WholeLook()
        let opened = ProtectedData.WholeLook.$current.withValue(look) { policy.open(item).map(\.name) }
        #expect(opened == .success("org.example.big"))
    }

    @Test(.fillsAFolderPastALimit) func aFolderTooFullStaysWhenTheLookFindsWhatPeelProtects() async throws {
        let directory = try TemporaryDirectory()
        let folder = try tooFull(in: directory, also: ["Family.photoslibrary"])
        let service = try service(in: directory)

        let kept = await MoveCount.$current.withValue(MoveCount()) { await service.trash([folder]) }

        #expect(kept.trashed.isEmpty)
        #expect(kept.failures.map(\.reason) == [.guarded(.holdsALibrary)])
    }

    @Test(.fillsAFolderPastALimit) func peelLeavesAFolderTooFullWhereItIs() async throws {
        let directory = try TemporaryDirectory()
        let folder = try tooFull(in: directory)

        let kept = try await service(in: directory).trash([folder])

        #expect(kept.trashed.isEmpty)
        #expect(kept.failures.map(\.reason) == [.guarded(.tooManyToLookThrough)])
    }

    @Test(.fillsAFolderPastALimit) func nextcloudsJournalIsLookedForInAFolderTooFullOnlyUnderAWholeLook() throws {
        let directory = try TemporaryDirectory()
        let big = try tooFull(in: directory).appending(path: "big", directoryHint: .isDirectory)
        try directory.file("home/Library/Caches/net.example.client/big/.sync_8a1f2c3d4e5b.db")

        SyncApp.$standIn.withValue({ $0 == .nextcloud }) {
            let synced = SyncedFolders()
            #expect(synced.keeper(of: big) == nil)
            let found = ProtectedData.WholeLook.$current.withValue(ProtectedData.WholeLook()) { synced.keeper(of: big) }
            guard case .app(.nextcloud, let journal)? = found else {
                Issue.record("no keeper under a whole look: \(String(describing: found))")
                return
            }
            #expect(journal.lastPathComponent == ".sync_8a1f2c3d4e5b.db")
        }
    }

    @Test(.fillsAFolderPastALimit) func aFolderTooFullThatNextcloudKeepsInStepStaysAtAMoveInTheApp() async throws {
        let directory = try TemporaryDirectory()
        let big = try tooFull(in: directory).appending(path: "big", directoryHint: .isDirectory)
        try directory.file("home/Library/Caches/net.example.client/big/.sync_8a1f2c3d4e5b.db")

        let kept = try await SyncApp.$standIn.withValue({ $0 == .nextcloud }) {
            let service = try service(in: directory)
            return await MoveCount.$current.withValue(MoveCount()) { await service.trash([big]) }
        }

        #expect(kept.trashed.isEmpty)
        guard case .guarded(.inTheCloud(.app(.nextcloud, _)))? = kept.failures.first?.reason else {
            Issue.record("not kept for Nextcloud: \(kept.failures.map(\.reason))")
            return
        }
    }
}

private final class Switch: Sendable {
    private let state = Mutex(false)

    var isOn: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }
}
