import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct FileSizeTests {
    @Test func whatAnItemIsIsAskedOnTheThreadOfItsMeasure() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("item", bytes: 16)
        let disk = DispatchSemaphore(value: 0)
        defer { disk.signal() }
        let answered = Mutex(false)

        let contents = await FileSize.contents(
            of: file, within: 0.2, walking: { _, _, _ in nil },
            kind: { _ in
                _ = disk.wait(timeout: .now() + 3_600)
                answered.withLock { $0 = true }
                return false
            }
        )

        #expect(contents == nil)
        #expect(!answered.withLock { $0 })
    }

    @Test func saysWhichPlacesHoldSomethingOnAThreadOfItsOwn() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("here", bytes: 1)

        #expect(await URL.present(among: [file, directory.url.appending(path: "gone")]) == [file])
    }

    /// What is measured is looked at by its own name as well as by what is inside it: a wallet's file or Terraform's
    /// state measured on its own, a `keystore` folder, and a repository's own folder.
    @Test func theMeasuredItemsOwnNameCounts() async throws {
        let directory = try TemporaryDirectory()
        let wallet = try directory.file("SomeCoin/wallet.dat", bytes: 100)
        let keys = try directory.file("Monero/mine.keys", bytes: 100)
        let state = try directory.file("infra/terraform.tfstate", bytes: 100)
        let stateBefore = try directory.file("infra/terraform.tfstate.backup", bytes: 100)
        let keystore = try directory.file("Ethereum/keystore/key", bytes: 100).deletingLastPathComponent()
        let repository = try directory.file("project/.hg/store/data", bytes: 100).deletingLastPathComponent().deletingLastPathComponent()
        let plain = try directory.file("Notes/notes.txt", bytes: 100)

        #expect(await FileSize.contents(of: wallet)?.holdsWallet == true)
        #expect(await FileSize.contents(of: keys)?.holdsWallet == true)
        #expect(await FileSize.contents(of: keystore)?.holdsWallet == true)
        #expect(await FileSize.contents(of: repository)?.holdsRepository == true)
        #expect(await FileSize.contents(of: state)?.holdsTerraformState == true)
        #expect(await FileSize.contents(of: stateBefore)?.holdsTerraformState == true)
        let plainHolds = await FileSize.contents(of: plain).map {
            $0.holdsWallet || $0.holdsRepository || $0.holdsTerraformState
        }
        #expect(plainHolds == false)
    }

    @Test func aFileThatIsAWalletIsSaidToBeOneAndAFolderToHoldOne() async throws {
        let directory = try TemporaryDirectory()
        let wallet = try directory.file("SomeCoin/wallet.dat", bytes: 100)
        let vault = try directory.file("Vaults/mine.kdbx", bytes: 100)

        #expect(HoldBack.seen(in: await FileSize.contents(of: wallet)) == .isAWallet)
        #expect(HoldBack.seen(in: await FileSize.contents(of: vault)) == .isAPasswordDatabase)
        #expect(HoldBack.seen(in: await FileSize.contents(of: wallet.deletingLastPathComponent())) == .holdsAWallet)
        let vaults = await FileSize.contents(of: vault.deletingLastPathComponent())
        #expect(HoldBack.seen(in: vaults) == .holdsAPasswordDatabase)
    }

    /// A file with several names is one file on the disk, so it is counted once. Adding up every name would
    /// report more than emptying the folder could ever free.
    @Test func countsAFileWithSeveralNamesOnce() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("tree")
        let original = try directory.file("tree/original.bin", bytes: 400_000)

        for name in ["second.bin", "third.bin", "fourth.bin"] {
            try FileManager.default.linkItem(at: original, to: folder.appending(path: name))
        }

        let size = try #require(await FileSize.reclaimableSize(of: folder))
        let one = ReclaimableSpace.allocated(original)

        #expect(one > 0)
        #expect(size == one, "four names for one file measured \(size) instead of \(one)")
    }

    /// A size is what removing the item would free. An APFS clone of a file kept elsewhere frees only what it holds
    /// alone, and a file with another name outside the folder frees nothing, since that name keeps it. A file whose
    /// names are all inside frees its blocks once.
    @Test func aFolderFreesOnlyWhatGoesWithIt() async throws {
        let directory = try TemporaryDirectory()
        let random = { (count: Int) in Data((0..<count).map { _ in UInt8.random(in: 0...255) }) }
        let stored = try directory.file("store/package.bin", contents: random(1_048_576))
        let shared = try directory.file("store/shared.bin", contents: random(524_288))
        let own = try directory.file("project/own.bin", contents: random(262_144))
        for url in [stored, shared, own] {
            let handle = try FileHandle(forWritingTo: url)
            try handle.synchronize()
            try handle.close()
        }
        let project = directory.url.appending(path: "project", directoryHint: .isDirectory)
        #expect(
            clonefile(
                stored.path(percentEncoded: false),
                project.appending(path: "clone.bin").path(percentEncoded: false),
                0
            ) == 0
        )
        try FileManager.default.linkItem(at: shared, to: project.appending(path: "linked.bin"))
        try FileManager.default.linkItem(at: own, to: project.appending(path: "own again.bin"))

        let size = try #require(await FileSize.reclaimableSize(of: project))

        #expect(size >= 262_144 && size < 262_144 + 131_072, "the project frees \(size), not what only its own file holds")
        #expect(try #require(await FileSize.reclaimableSize(of: project.appending(path: "linked.bin"))) == 0)
    }

    @Test func theClonesOfAFileCountOnceWhenTheyAllGoTogether() async throws {
        let directory = try TemporaryDirectory()
        let original = try directory.savedFile("tree/original.bin", bytes: 1_048_576)
        let folder = original.deletingLastPathComponent()
        try directory.clone(original, to: folder.appending(path: "copy.bin"))

        let together = try #require(await FileSize.contents(of: folder))
        try directory.clone(original, to: directory.url.appending(path: "elsewhere.bin"))
        let apart = try #require(await FileSize.contents(of: folder))

        let blocks = ReclaimableSpace.allocated(original)
        #expect(together.size == blocks, "moving both frees them once")
        #expect(apart.size == 0, "the copy elsewhere keeps them")
        #expect([together.taken, apart.taken] == [blocks, blocks], "they take the disk once")
    }

    @Test func aCloneChangedSinceCountsOnlyWhatItHoldsAlone() async throws {
        let directory = try TemporaryDirectory()
        let original = try directory.savedFile("tree/original.bin", bytes: 1_048_576)
        let changed = original.deletingLastPathComponent().appending(path: "changed.bin")
        try directory.clone(original, to: changed)
        let handle = try FileHandle(forWritingTo: changed)
        try handle.write(contentsOf: Data("changed".utf8))
        try handle.synchronize()
        try handle.close()

        let size = try #require(await FileSize.reclaimableSize(of: original.deletingLastPathComponent()))

        // macOS says no more of two files that share a part of their blocks, so the rest is not promised.
        #expect(size == ReclaimableSpace.of(original) + ReclaimableSpace.of(changed))
        #expect(size > 0 && size < 1_048_576)
    }

    /// macOS counts no clone changed since, which keeps what it did not change. So here the size is far too big.
    @Test func aCloneElsewhereChangedSinceKeepsWhatItSharesAndTheSizeDoesNotKnowIt() async throws {
        let directory = try TemporaryDirectory()
        let original = try directory.savedFile("tree/original.bin", bytes: 1_048_576)
        let folder = original.deletingLastPathComponent()
        let elsewhere = directory.url.appending(path: "elsewhere.bin")
        try directory.clone(original, to: folder.appending(path: "copy.bin"))
        try directory.clone(original, to: elsewhere)
        let handle = try FileHandle(forWritingTo: elsewhere)
        try handle.write(contentsOf: Data("changed".utf8))
        try handle.synchronize()
        try handle.close()

        let size = try #require(await FileSize.reclaimableSize(of: folder))
        let before = ReclaimableSpace.of(elsewhere)
        try FileManager.default.removeItem(at: folder)
        let kept = ReclaimableSpace.of(elsewhere) - before

        #expect(size == ReclaimableSpace.allocated(elsewhere))
        #expect(kept > size / 2, "the copy elsewhere still holds \(kept) of the \(size) said to go free")
    }

    @Test func aFileWithEveryNameInsideAndACloneElsewhereFreesNothing() async throws {
        let directory = try TemporaryDirectory()
        let original = try directory.savedFile("tree/original.bin", bytes: 524_288)
        try FileManager.default.linkItem(
            at: original, to: original.deletingLastPathComponent().appending(path: "again.bin")
        )
        try directory.clone(original, to: directory.url.appending(path: "elsewhere.bin"))

        let contents = try #require(await FileSize.contents(of: original.deletingLastPathComponent()))

        #expect(contents.size == 0)
        #expect(contents.taken == ReclaimableSpace.allocated(original))
    }

    /// A folder whose files are mostly APFS clones of a copy kept elsewhere takes its full size on disk and frees
    /// little, which is what tells a copy that shares its storage from one that is all its own.
    @Test func saysWhenAFolderSharesMostOfItsStorage() async throws {
        let directory = try TemporaryDirectory()
        let random = { (count: Int) in Data((0..<count).map { _ in UInt8.random(in: 0...255) }) }
        let stored = try directory.file("original/Example.app/payload.bin", contents: random(1_048_576))
        let own = try directory.file("copy/Example.app/own.bin", contents: random(65_536))
        for url in [stored, own] {
            let handle = try FileHandle(forWritingTo: url)
            try handle.synchronize()
            try handle.close()
        }
        let copy = directory.url.appending(path: "copy/Example.app", directoryHint: .isDirectory)
        let clone = copy.appending(path: "payload.bin").path(percentEncoded: false)
        #expect(clonefile(stored.path(percentEncoded: false), clone, 0) == 0)

        let shared = try #require(await FileSize.contents(of: copy))
        #expect(shared.taken >= 1_048_576 + 65_536)
        #expect(shared.sharesMostOfItsStorage)
        let alone = try directory.file("alone/Example.app/payload.bin", contents: random(1_048_576))
        let ownCopy = try #require(await FileSize.contents(of: alone.deletingLastPathComponent()))
        #expect(!ownCopy.sharesMostOfItsStorage)
    }

    /// A walk releases what it reads as it goes, rather than holding every name until it ends. The check runs in
    /// a process of its own: the footprint covers the whole process, and suites running in parallel would add
    /// their own allocations to it.
    @Test func aWalkLetsGoOfWhatItReadAsItGoes() async {
        await #expect(processExitsWith: .success, "eight walks of 8,000 entries held what they read until their caller let go") {
            if try FileSizeTests.heldByEightWalks() >= 12 << 20 {
                exit(EXIT_FAILURE)
            }
        }
    }

    /// Returns how much more memory the process holds after eight walks, before their autorelease pool drains.
    private static func heldByEightWalks() throws -> UInt64 {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("tree")
        for index in 0..<8_000 {
            FileManager.default.createFile(atPath: folder.appending(path: "file-\(index)").path, contents: nil)
        }
        let before = footprint()
        var held: UInt64 = 0
        autoreleasepool {
            for _ in 0..<8 {
                _ = FileSize.walk(folder, unless: { false })
            }
            let after = footprint()
            held = after > before ? after - before : 0
        }
        return held
    }

    static func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? info.phys_footprint : 0
    }

    @Test func stillAddsUpSeparateFiles() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("tree")
        try directory.file("tree/a.bin", bytes: 100_000)
        try directory.file("tree/b.bin", bytes: 100_000)

        #expect(try #require(await FileSize.reclaimableSize(of: folder)) >= 200_000)
    }

    /// A folder macOS will not open has no known size. Read as zero, it would fall under Space's size floor and
    /// never be shown.
    @Test(.permissionsHold) func knowsNoSizeForAFolderItCannotOpen() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("closed")
        try directory.file("closed/a.bin", bytes: 100_000)
        try directory.setPermissions(0, of: "closed")
        defer { try? directory.setPermissions(0o755, of: "closed") }

        #expect(await FileSize.contents(of: folder)?.couldNotBeRead == true)
        #expect(await FileSize.reclaimableSize(of: folder) == nil)
    }

    /// A folder inside that macOS will not open leaves the walk short: its size, and whatever wallet or repository
    /// it holds, were never seen. So the folder around it is not known either.
    @Test(.permissionsHold) func knowsNoSizeForAFolderItCannotReadToTheEnd() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Vendor")
        try directory.file("Vendor/settings.plist", bytes: 100_000)
        try directory.file("Vendor/Private/wallet.dat", bytes: 100_000)
        try directory.setPermissions(0, of: "Vendor/Private")
        defer { try? directory.setPermissions(0o755, of: "Vendor/Private") }

        #expect(await FileSize.contents(of: folder)?.couldNotBeRead == true)
        #expect(await FileSize.reclaimableSize(of: folder) == nil)
    }

    @Test(.permissionsHold) func tellsAFolderClosedByItsPermissionsApart() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Vendor")
        try directory.file("Vendor/settings.plist", bytes: 100)
        try directory.file("Vendor/rootonly/state", bytes: 100)
        try directory.setPermissions(0, of: "Vendor/rootonly")
        defer { try? directory.setPermissions(0o755, of: "Vendor/rootonly") }

        let contents = try #require(await FileSize.contents(of: folder))

        #expect(contents.couldNotBeRead)
        #expect(contents.closedByPermissions, "Full Disk Access doesn't open a folder its permissions close")
        #expect(HoldBack.seen(in: contents) == .closedByPermissions)
        let refusedOtherwise = FolderContents(size: 0, holdsRepository: false, couldNotBeRead: true)
        #expect(HoldBack.seen(in: refusedOtherwise) == .couldNotBeRead)
    }

    /// A folder that goes away while the walk goes on holds nothing any more, which is no reason to doubt the rest:
    /// an app that makes and removes folders in its cache as it runs would otherwise leave that cache never known.
    @Test func aFolderThatGoesAwayDuringTheWalkLeavesTheRestKnown() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Cache")
        try directory.file("Cache/work-in-progress/part.bin", bytes: 100_000)
        try directory.directory("elsewhere")
        var hasMoved = false
        let contents = FileSize.walk(folder, unless: {
            if !hasMoved {
                hasMoved = true
                try? FileManager.default.moveItem(at: folder.appending(path: "work-in-progress"), to: directory.url.appending(path: "elsewhere/work-in-progress"))
            }
            return false
        })

        #expect(hasMoved)
        #expect(contents?.couldNotBeRead == false)
    }

    /// An item whose own attributes macOS will not give, because the folder around it cannot be searched, is not
    /// known either, and never reads as zero. An item that is not there at all holds nothing.
    @Test(.permissionsHold) func knowsNoSizeForAnItemItCannotLookAt() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("closed/a.bin", bytes: 100_000)
        let folder = try directory.directory("closed/inner")
        try directory.file("closed/inner/b.bin", bytes: 100_000)
        try directory.setPermissions(0, of: "closed")
        defer { try? directory.setPermissions(0o755, of: "closed") }

        #expect(await FileSize.reclaimableSize(of: file) == nil)
        #expect(await FileSize.reclaimableSize(of: folder) == nil)
        #expect(await FileSize.contents(of: file)?.couldNotBeRead == true)
        #expect(await FileSize.reclaimableSize(of: directory.url.appending(path: "not there")) == 0)
    }

    /// `reclaimableSize(of:)` makes the same walk as `contents(of:)`, so both report the same size.
    @Test func measuresAFolderThatAnswers() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("tree")
        try directory.file("tree/a.bin", bytes: 100_000)

        let measured = try #require(await FileSize.reclaimableSize(of: folder))
        #expect(measured >= 100_000)
        #expect(await FileSize.contents(of: folder)?.size == measured)
    }

    /// The budget is not checked against the clock: the suites run in parallel, so this task can resume many
    /// seconds late through no fault of the code under test.
    @Test func comesBackFromAFolderTooBigForItsBudget() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("wide")
        for index in 0..<200 {
            try directory.file("wide/folder\(index)/file.bin", bytes: 4_096)
        }

        let measured = await FileSize.reclaimableSize(of: folder, within: 0.001)

        // Either it finished, or it ran out of budget. Never a hang, and never a wrong number.
        if let measured { #expect(measured >= 4_096) }
    }

    /// A folder that is only big runs out of budget like a wedged one, but its walk does finish. The answer is
    /// kept for whoever asks next, so the folder does not stay unknown until Peel is relaunched.
    @Test func aWalkThatFinishesLateAnswersTheNextQuestion() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("big")
        try directory.file("big/a.bin", bytes: 8_192)
        for index in 0..<300 {
            try directory.file("big/folder\(index)/file.bin", bytes: 16)
        }

        #expect(await FileSize.reclaimableSize(of: folder, within: 0) == nil, "no budget at all, so nothing can be known yet")
        var later: Int64?
        try await until("the late walk answers the next question", pause: .milliseconds(20), asking: {
            later = await FileSize.reclaimableSize(of: folder, within: 0)
            return later != nil
        })
        #expect(await FileSize.contents(of: folder)?.size == later)
        #expect(try #require(later) >= 8_192)
    }

    /// Someone may still be waiting when a late walk finishes: that one takes the answer, and the question after it
    /// walks the folder again, so the folder is still unknown only once. The first waiter starts the walk and counts
    /// what it reads, the second joins with no budget and gives up, and the first is then still waiting. The second
    /// asks at high priority, since a test waiting in the shared pool can be scheduled only after the walk ended, and
    /// each attempt that still misses it walks a folder twice as big.
    @Test func aLateWalkTakenBySomeoneStillWaitingLeavesTheFolderKnowable() async throws {
        var isSetUp = false
        var entries = 1_000
        while !isSetUp, entries <= 16_000 {
            defer { entries *= 2 }
            let directory = try TemporaryDirectory()
            let folder = try directory.directory("big")
            for index in 0..<entries {
                try directory.file("big/folder\(index)/file.bin", bytes: 16)
            }
            let read = ScanCount()
            let isAnswered = Mutex(false)
            let patient = Task {
                let contents = await ScanCount.$current.withValue(read) {
                    await FileSize.contents(of: folder, within: 60)
                }
                isAnswered.withLock { $0 = true }
                return contents
            }
            // An answer here means the walk ended before this question joined it, so the two were not set up.
            let impatient = await Task.detached(priority: .high) {
                try? await until("the walk reads the folder") { read.value != 0 }
                return await FileSize.contents(of: folder, within: 0)
            }.value
            guard impatient == nil, !isAnswered.withLock({ $0 }) else {
                _ = await patient.value
                continue
            }
            isSetUp = true
            #expect(await patient.value != nil)

            try await until("the folder is known again once the walk was taken", pause: .milliseconds(20), asking: {
                await FileSize.reclaimableSize(of: folder, within: 0) != nil
            })
        }
        #expect(isSetUp, "the walk always finished before the second question joined it")
    }

    /// A canceled question comes back at once with nothing. That says nothing about the folder, so it is not
    /// marked as one that never answers, and the next question gets the real size.
    @Test func aQuestionThatWasWithdrawnBlamesNothingOnTheFolder() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("tree")
        try directory.file("tree/a.bin", bytes: 100_000)

        let task = Task { () -> Int64? in
            try? await until("the task is canceled") { Task.isCancelled }
            return await FileSize.reclaimableSize(of: folder, within: 3_600)
        }
        task.cancel()

        #expect(await task.value == nil, "nobody wanted it, so nothing was walked for it")
        #expect(try #require(await FileSize.reclaimableSize(of: folder)) >= 100_000)
    }

    /// A walk can be held inside one read for minutes (a file provider's folder), where it cannot see it was
    /// stopped. The question after a withdrawn one, which is how a rescan follows the scan it cancels, walks the
    /// folder again instead of waiting its whole budget on that walk.
    @Test func aQuestionAfterAWithdrawnOneWalksTheFolderAgain() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("held")
        try directory.file("held/a.bin", bytes: 4_096)
        let read = DispatchSemaphore(value: 0)
        let walks = Mutex(0)
        let walking: FileSize.Walker = { url, scan, isStopped in
            guard walks.withLock({ walks in walks += 1; return walks > 1 }) else {
                read.wait()
                return nil
            }
            return FileSize.walk(url, countingFor: scan, unless: isStopped)
        }
        defer { read.signal() }

        let withdrawn = Task { await FileSize.contents(of: folder, within: 60, walking: walking) }
        try await until("the walk starts") { walks.withLock { $0 } > 0 }
        withdrawn.cancel()
        #expect(await withdrawn.value == nil)

        let question = await timedWhereItRuns { await FileSize.contents(of: folder, within: 5, walking: walking) }
        #expect(question.value != nil)
        #expect(question.took < .seconds(4), "the question waited on the walk that was stopped")
    }

    /// A late answer describes the folder as it was when the walk ended. It is handed over while that is recent,
    /// and a question after that walks the folder again: a rescan an hour later is never fed the old size and date.
    @Test func aLateAnswerIsHandedOverOnlyWhileItIsRecent() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("late")
        try directory.file("late/a.bin", bytes: 4_096)
        let walks = Mutex(0)
        let thread = Mutex<Thread?>(nil)
        // Each walk waits for its turn, so it lands only after the question that started it gave up.
        let turn = DispatchSemaphore(value: 0)
        defer { (0..<3).forEach { _ in turn.signal() } }
        let walking: FileSize.Walker = { url, scan, isStopped in
            thread.withLock { $0 = Thread.current }
            turn.wait()
            defer { walks.withLock { $0 += 1 } }
            return FileSize.walk(url, countingFor: scan, unless: isStopped)
        }
        func ask(within budget: TimeInterval, keepingLateAnswersFor life: Duration) async -> FolderContents? {
            await FileSize.contents(of: folder, within: budget, walking: walking, keepingLateAnswersFor: life)
        }
        func landALateAnswer() async throws {
            let before = walks.withLock { $0 }
            #expect(await ask(within: 0, keepingLateAnswersFor: .zero) == nil)
            turn.signal()
            // The answer lands as the last thing the thread of the walk does.
            try await until("the late walk lands", pause: .milliseconds(5)) {
                walks.withLock { $0 } != before && thread.withLock { $0?.isFinished } == true
            }
        }

        try await landALateAnswer()
        #expect(await ask(within: 5, keepingLateAnswersFor: .seconds(3600)) != nil)
        #expect(walks.withLock { $0 } == 1, "a recent answer was walked for again")

        try await landALateAnswer()
        try await Task.sleep(for: .milliseconds(100))
        turn.signal()
        #expect(await ask(within: 5, keepingLateAnswersFor: .milliseconds(50)) != nil)
        #expect(walks.withLock { $0 } == 3, "an old answer was handed over")
    }

    @Test func aLateAnswerIsNotHandedOverOncePeelMovedSomethingOutOfTheFolder() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("late")
        let cache = try directory.file("late/inside/a.bin", bytes: 4_096)
        let trash = try directory.directory("home/.Trash")
        let walks = Mutex(0)
        let thread = Mutex<Thread?>(nil)
        let turn = DispatchSemaphore(value: 0)
        defer { (0..<2).forEach { _ in turn.signal() } }
        let walking: FileSize.Walker = { url, scan, isStopped in
            thread.withLock { $0 = Thread.current }
            turn.wait()
            defer { walks.withLock { $0 += 1 } }
            return FileSize.walk(url, countingFor: scan, unless: isStopped)
        }
        #expect(await FileSize.contents(of: folder, within: 0, walking: walking, keepingLateAnswersFor: .zero) == nil)
        turn.signal()
        // The answer lands as the last thing the thread of the walk does.
        try await until("the late walk lands", pause: .milliseconds(5)) {
            walks.withLock { $0 } > 0 && thread.withLock { $0?.isFinished } == true
        }
        let service = TrashService(
            environment: SearchEnvironment(homeDirectory: directory.url.appending(path: "home"), rootDirectory: directory.url)
        ) { url in
            let destination = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }

        _ = await service.trash([cache])
        turn.signal()
        let after = await FileSize.contents(
            of: folder, within: 5, walking: walking, keepingLateAnswersFor: .seconds(3600)
        )

        #expect(walks.withLock { $0 } == 2, "an answer from before Peel moved something out of the folder was handed over")
        #expect(after?.size == 0)
    }

    /// A walk nobody wants anymore stops at the next entry instead of reading the folder to its end.
    @Test func aWalkNobodyWantsStopsWhereItIs() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("tree")
        for index in 0..<50 {
            try directory.file("tree/\(index).bin", bytes: 1_000)
        }

        #expect(FileSize.walk(folder, unless: { true }) == nil)
        #expect(try #require(FileSize.walk(folder, unless: { false })).size >= 50_000)
    }

    /// Two pages can ask about one folder at once (Space and an app's page both measure a cache). They wait
    /// for one walk and both get its answer.
    @Test func twoQuestionsAboutOneFolderGetTheSameAnswer() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("tree")
        try directory.file("tree/a.bin", bytes: 100_000)

        async let first = FileSize.reclaimableSize(of: folder)
        async let second = FileSize.reclaimableSize(of: folder)
        let (one, two) = (await first, await second)

        #expect(try #require(one) >= 100_000)
        #expect(one == two)
    }

    /// A folder that did not answer in time is not walked a second time, so its budget is paid only once.
    @Test func doesNotPayTheBudgetTwiceForTheSameFolder() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("tree")
        // Wide enough that a walk cannot finish in no time at all, which is what makes the first answer unknown.
        for index in 0..<300 {
            try directory.file("tree/folder\(index)/file.bin", bytes: 16)
        }

        #expect(await FileSize.reclaimableSize(of: folder, within: 0) == nil, "no budget at all, so nothing can be known yet")

        // Asked again, with a real budget: the answer comes from what is known about the folder, not from a
        // second walk waited out. The same folder written with a trailing slash is the same key.
        let withSlash = URL(filePath: folder.path(percentEncoded: false) + "/", directoryHint: .isDirectory)
        let (_, took) = await timedWhereItRuns {
            _ = await FileSize.reclaimableSize(of: folder, within: FileSize.budget)
            _ = await FileSize.reclaimableSize(of: withSlash, within: FileSize.budget)
        }
        #expect(took < .seconds(FileSize.budget), "a question about a folder being walked paid a budget of its own")
    }

    /// The walk that measures a folder also says whether a repository is in it, at any depth, because that
    /// is what stops the folder being selected for removal on the user's behalf.
    @Test func reportsARepositoryFoundAtAnyDepth() async throws {
        let directory = try TemporaryDirectory()
        let plain = try directory.directory("plain")
        try directory.file("plain/a/b/c/notes.txt")
        let holding = try directory.directory("holding")
        try directory.file("holding/a/b/c/project/.git/HEAD")

        #expect(await FileSize.contents(of: plain)?.holdsRepository == false)
        #expect(await FileSize.contents(of: holding)?.holdsRepository == true)
    }

    /// Git is not the only one: a Mercurial, Subversion, or Jujutsu working copy can also hold work that exists
    /// nowhere else.
    @Test func reportsEveryKindOfRepository() async throws {
        let directory = try TemporaryDirectory()
        for marker in [".git", ".hg", ".svn", ".jj"] {
            let folder = try directory.directory("holding\(marker)")
            try directory.file("holding\(marker)/project/\(marker)/HEAD")
            #expect(await FileSize.contents(of: folder)?.holdsRepository == true, "\(marker) was not seen")
        }
    }

    /// The same walk reports a wallet or a signing key inside. A Homebrew cask can name a coin app's whole data
    /// folder, and the keys are in it.
    @Test func reportsAWalletFoundAtAnyDepth() async throws {
        let directory = try TemporaryDirectory()
        let plain = try directory.directory("plain")
        try directory.file("plain/a/b/notes.txt")
        let core = try directory.directory("core")
        try directory.file("core/wallet.dat", bytes: 64)
        let electrum = try directory.directory("electrum")
        try directory.file("electrum/wallets/default_wallet")
        let bisq = try directory.directory("bisq")
        try directory.file("bisq/btc_mainnet/wallet/bisq_BTC.wallet")
        let android = try directory.directory("android")
        try directory.file("android/keystore/release")

        #expect(await FileSize.contents(of: plain)?.holdsWallet == false)
        for folder in [core, electrum, bisq, android] {
            #expect(await FileSize.contents(of: folder)?.holdsWallet == true, "\(folder.lastPathComponent) reads as holding no wallet")
        }
    }

    @Test func reportsVirtualMachinesAndBottlesInside() async throws {
        let directory = try TemporaryDirectory()
        var holding: [URL] = []
        for (folder, file) in [
            ("library", "library/Sonoma.vbvm/Disk.img"), ("parallels", "parallels/Windows 11.pvm/config.pvs"),
            ("fusion", "fusion/Fedora.vmwarevm/Fedora.vmx"), ("utm", "utm/Debian.utm/config.plist"),
            ("viable", "viable/Ventura.vimi/Settings.plist"), ("bottles", "bottles/Steam/drive_c/windows/win.ini"),
            ("machines", "machines/DOS 6/86box.cfg"),
        ] {
            holding.append(try directory.directory(folder))
            try directory.file(file, bytes: 64)
        }
        let alone = try directory.directory("Alone.vbvm")
        try directory.file("Alone.vbvm/Disk.img", bytes: 64)
        let lookalike = try directory.directory("lookalike")
        try directory.file("lookalike/drive_cache/data", bytes: 64)
        try directory.file("lookalike/86box_global.cfg", bytes: 64)
        try directory.file("lookalike/notes.utm.txt", bytes: 64)
        try directory.file("lookalike/.utm", bytes: 64)

        for folder in holding + [alone] {
            #expect(await FileSize.contents(of: folder)?.holdsVirtualMachines == true, "\(folder.lastPathComponent)")
        }
        #expect(await FileSize.contents(of: lookalike)?.holdsVirtualMachines == false)
    }

    @Test func reportsWorkAnAppNamesDirectlyInside() async throws {
        let directory = try TemporaryDirectory()
        let novels = try directory.directory("novels")
        try directory.file("novels/Backups/My Novel.bak.zip", bytes: 64)
        let library = try directory.directory("library")
        try directory.file("library/library-backup.sqlite", bytes: 64)
        let resolve = try directory.directory("resolve")
        try directory.file("resolve/Resolve Disk Database/Resolve Projects/Project.db", bytes: 64)
        let empty = try directory.directory("empty")
        try directory.directory("empty/Backups")
        try directory.directory("empty/Resolve Disk Database")
        let deeper = try directory.directory("deeper")
        try directory.file("deeper/User/globalStorage/state.vscdb.backup", bytes: 64)
        let lookalike = try directory.directory("lookalike")
        try directory.file("lookalike/Backupify/settings.json", bytes: 64)
        try directory.file("lookalike/Resolve Cache/clip.bin", bytes: 64)

        for folder in [novels, library, resolve] {
            #expect(await FileSize.contents(of: folder)?.holdsWorkMadeWithAnApp == true, "\(folder.lastPathComponent)")
        }
        for folder in [empty, deeper, lookalike] {
            #expect(await FileSize.contents(of: folder)?.holdsWorkMadeWithAnApp == false, "\(folder.lastPathComponent)")
        }
    }

    @Test func reportsAFolderThatAlwaysHoldsWorkAtAnyDepth() async throws {
        let directory = try TemporaryDirectory()
        let holding = [
            "factory/saves/base.zip", "valley/Saves/Farm_1/SaveGameInfo", "station/memcards/shared_card_1.mcd",
            "states/savestates/1.sav", "sandboxed/Data/Library/Application Support/Battle_1.18/saves/Turn_3.gz",
            "launcher/profiles/Pack/saves/World/level.dat", "unreal/Reef/Saved/SaveGames/Slot0.sav",
            "vendor/ExampleIDE2025.2/scratches/scratch.sql", "data/consoles/db/1a2b/console.sql",
            "container/Data/Library/Autosave Information/Unsaved Example Document.rtf",
            "shown/saves/.DS_Store", "shown/saves/World/level.dat",
        ]
        let holdingNone = [
            "bare/settings.json", "finder/saves/.DS_Store", "finder/settings.json", "file/Data/saves",
            "lookalike/autosaves/a.json", "lookalike/saves.cache/a.json", "lookalike/saved/a.json",
        ]
        for file in holding + holdingNone { try directory.file(file, bytes: 64) }
        try directory.directory("bare/saves")

        for (files, expected) in [(holding, true), (holdingNone, false)] {
            for name in Set(files.map { $0.prefix { $0 != "/" } }) {
                let contents = await FileSize.contents(of: directory.url.appending(path: name))
                #expect(contents?.holdsWorkMadeWithAnApp == expected, "\(name)")
            }
        }
    }

    /// The names wallets and their keys go by, as each project's documentation or source gives them, and names
    /// that only look close.
    @Test func knowsTheNamesWalletsAndTheirKeysGoBy() {
        let wallets = [
            "wallet.dat", "zingo-wallet.dat", "wallets", "wallets2", "keystore", "keystores", "bisq_BTC.wallet",
            "exodus.wallet", "mine.keys", "account.mmdbdoc_v1", "hsm_secret", "emergency.recover", "channel.backup",
            "seed.dat", "wallet.seed", "mnemonics", "keyring-file", "keyring-test", "priv_validator_key.json",
            "sui.keystore", "sqlite_wallets", "encryption-identity.txt", ".aptos", "Wallet.DAT",
            "wallet.dat.2026-10-05-12-30", "zecwallet-light-wallet.backup.1767225600.dat", "node_seed.dat",
            "channel_seed.dat", "voting-keystore.json", "all-accounts.keystore.json", "masterseed.json", "wallets.ldb",
            "WalletBackups", "starknet_open_zeppelin_accounts.json", "wallet.jmdat", "default_wallet_1767225600.legacy.bak",
            "hello_world-keypair.json",
        ]
        for name in wallets {
            #expect(FileSize.isWallet(name), "\(name) was not read as a wallet")
        }
        for name in ["notes.txt", "keys", "wallet.datx", "seed.txt", "keystore.txt", "Wallets.app", ".bitmonero"] {
            #expect(!FileSize.isWallet(name), "\(name) was read as a wallet")
        }
    }

    @Test func aFolderNamedLikeAKeyFileIsNoWallet() {
        for name in ["lodash.keys", "Accounts.mmdbdoc_v1", "old.jmdat", "main.legacy.bak", "demo-keypair.json"] {
            #expect(!FileSize.isWallet(name, isAFile: false) && FileSize.isWallet(name), "\(name)")
        }
        for name in ["exodus.wallet", "wallets", "keystore", "wallet.dat"] {
            #expect(FileSize.isWallet(name, isAFile: false), "\(name)")
        }
    }

    @Test func knowsAPasswordDatabaseAndItsKeyFile() {
        for name in [
            "Passwords.kdbx", "VAULT.KDBX", "Vault.keyx", "1Password.opvault", "1Password.agilekeychain",
            "Old.legacyagilekeychain",
        ] {
            #expect(FileSize.isPasswordDatabase(name), "\(name)")
        }
        for name in ["Passwords.kdbx.lock", "notes.key", "kdbx", "Passwords.kdb", "opvault", "Vault.opvault.zip"] {
            #expect(!FileSize.isPasswordDatabase(name), "\(name)")
        }
    }

    /// A folder whose contents are only in the cloud is skipped: listing it fetches the whole tree from the
    /// provider and adds nothing, since it holds no local bytes. Ordinary folders are not dataless.
    @Test func doesNotWalkIntoAFolderThatIsOnlyInTheCloud() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("plain")
        try directory.file("plain/file.txt")

        #expect(!FileSize.isDataless(folder))
        #expect(!FileSize.isDataless(directory.url.appending(path: "missing")))
    }

    /// A folder's own date says nothing about a file rewritten deep inside it, so the walk checks the date of
    /// every entry it passes.
    @Test func reportsTheNewestWriteFoundAtAnyDepth() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("support")
        let log = try directory.file("support/logs/agent.log")
        let lastYear = Date(timeIntervalSinceNow: -365 * 24 * 60 * 60)
        let lastMonth = Date(timeIntervalSinceNow: -30 * 24 * 60 * 60)
        try FileManager.default.setAttributes(
            [.modificationDate: lastMonth],
            ofItemAtPath: log.path(percentEncoded: false)
        )
        for old in [log.deletingLastPathComponent(), folder] {
            try FileManager.default.setAttributes(
                [.modificationDate: lastYear],
                ofItemAtPath: old.path(percentEncoded: false)
            )
        }

        let newest = try #require(await FileSize.contents(of: folder)?.newestChange)

        #expect(abs(newest.timeIntervalSince(lastMonth)) < 1)
    }

}
