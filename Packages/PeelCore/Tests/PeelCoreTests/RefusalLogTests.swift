import Foundation
@testable import PeelCommandLine
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

struct RefusalLogTests {
    private func failure(_ path: String, _ reason: TrashFailure.Reason) -> TrashFailure {
        TrashFailure(url: URL(filePath: path), reason: reason)
    }

    private func trash(in directory: borrowing TemporaryDirectory) throws -> (service: TrashService, folder: URL) {
        let folder = try directory.directory("Trash")
        let service = TrashService(
            environment: SearchEnvironment(homeDirectory: directory.url, rootDirectory: directory.url)
        ) { url in
            let destination = folder.appending(path: UUID().uuidString + " " + url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
        return (service, folder)
    }

    @Test func writesWhatStayedAndWhy() async throws {
        let directory = try TemporaryDirectory()
        let log = RefusalLog(url: directory.url.appending(path: "Peel/refusals.json"))

        await log.add(
            [
                failure("/Users/me/Library/Mail", .guarded(.protectedLocation)),
                failure("/Users/me/x.bin", .failed("no such file")),
            ],
            source: "Editor",
            tool: "applications"
        )

        let records = try #require(await RefusalLog(url: log.url).load().records)
        #expect(records.count == 2)
        #expect(records.allSatisfy { $0.source == "Editor" && $0.tool == "applications" })
        #expect(Set(records.map(\.reason)) == ["protected-place", "failed"])
        #expect(records.first { $0.reason == "failed" }?.detail == "no such file")
        #expect(records.first { $0.reason == "protected-place" }?.detail == nil)
    }

    @Test func forgetsTheRemovalsItIsGivenWhole() async throws {
        let directory = try TemporaryDirectory()
        let log = RefusalLog(url: directory.url.appending(path: "Peel/refusals.json"))
        let forgotten = UUID()
        let kept = UUID()
        let first = [failure("/Users/me/a.bin", .locked), failure("/Users/me/b.bin", .locked)]
        await log.add(first, source: "One", tool: "applications", batch: forgotten)
        await log.add([failure("/Users/me/c.bin", .locked)], source: "Two", tool: "applications", batch: kept)

        #expect(await log.forget(batches: [forgotten]))

        #expect(await log.load().records?.map(\.source) == ["Two"])
        #expect(await RefusalLog(url: log.url).load().records?.map(\.source) == ["Two"], "it was only in memory")
    }

    /// History records nothing when nothing moved, but the refusals are still written: a removal where
    /// everything stayed is the one most worth a record.
    @Test func recordsARemovalWhereNothingMoved() async throws {
        let directory = try TemporaryDirectory()
        let log = RemovalLog(url: directory.url.appending(path: "Peel/removals.json"))
        let refusals = RefusalLog(url: directory.url.appending(path: "Peel/refusals.json"))
        let result = TrashResult(failures: [failure("/Users/me/Library/Mail", .guarded(.protectedLocation))])

        #expect(await Removals.record(result, from: "Editor", sizes: [:], tool: "applications", in: log, refusals: refusals))

        #expect(await RemovalLog(url: log.url).load().records?.isEmpty == true)
        #expect(await RefusalLog(url: refusals.url).load().records?.map(\.reason) == ["protected-place"])
    }

    /// History is the way back for what just moved, so it is written before the refusals: while the refusal log
    /// waits for another writer, what moved is already in History.
    @Test func writesHistoryBeforeTheRefusals() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Peel")
        let history = folder.appending(path: "removals.json")
        let log = RemovalLog(url: history)
        let refusals = RefusalLog(url: folder.appending(path: "refusals.json"))
        let moved = TrashedItem(
            originalURL: URL(filePath: "/Users/me/Library/Caches/com.example.app"),
            trashedURL: URL(filePath: "/Users/me/.Trash/com.example.app"),
            date: .now
        )
        let result = TrashResult(
            trashed: [moved], failures: [failure("/Users/me/Library/Mail", .guarded(.protectedLocation))]
        )
        // Another writer holds the refusal log's lock and, like another process, lets go on a thread of its own, since
        // waiting for the lock holds one of the threads this process's tasks run on.
        let lockFile = folder.appending(path: "refusals.json.lock").path(percentEncoded: false)
        let lock = open(lockFile, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        flock(lock, LOCK_EX)
        let isInHistory = Mutex(false)
        Thread {
            let path = history.path(percentEncoded: false)
            let deadline = Date.now.addingTimeInterval(60)
            while !FileManager.default.fileExists(atPath: path), Date.now < deadline { usleep(20_000) }
            isInHistory.withLock { $0 = FileManager.default.fileExists(atPath: path) }
            flock(lock, LOCK_UN)
            close(lock)
        }.start()

        #expect(await Removals.record(result, from: "Editor", sizes: [:], tool: "applications", in: log, refusals: refusals))
        #expect(isInHistory.withLock { $0 }, "History waited for the refusals")
    }

    @Test func keepsWhichAppSyncsWhatItRefused() async throws {
        let directory = try TemporaryDirectory()
        let log = RefusalLog(url: directory.url.appending(path: "Peel/refusals.json"))
        let syncthing = GuardRefusal.inTheCloud(.app(.syncthing, marker: URL(filePath: "/Users/me/.stfolder")))

        await log.add(
            [failure("/Users/me/Documents/a.pdf", .guarded(syncthing)), failure("/Users/me/b.pdf", .guarded(.inTheCloud(.cloud)))],
            source: "Duplicates", tool: "duplicates"
        )

        let records = try #require(await log.load().records)
        #expect(records.map { TrashFailure.Reason(name: $0.reason, detail: $0.detail) } == [
            .guarded(syncthing), .guarded(.inTheCloud(.cloud)),
        ])
    }

    @Test func nothingIsWrittenWhenNothingWasRefused() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "Peel/refusals.json")

        await RefusalLog(url: url).add([], source: "Editor", tool: "applications")

        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
    }

    @Test func neverWritesMoreThanItReadsBack() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "Peel/refusals.json")
        let log = RefusalLog(url: url, readLimit: 4_096)
        let removals = [UUID(), UUID(), UUID()]
        for (index, batch) in removals.enumerated() {
            let failures = (0..<8).map { failure("/Users/me/書類書類書類/\(index)/\($0)", .lastCopy) }
            let date = Date(timeIntervalSince1970: Double(index) * 60)
            await log.add(failures, source: "Editor", tool: "duplicates", batch: batch, date: date)
        }

        let read = await RefusalLog(url: url, readLimit: 4_096).load()

        let batches = try #require(read.records, "the list grew past what it reads back").map(\.batch)
        #expect(batches.filter { $0 == removals[2] }.count == 8, "the newest removal was not kept whole")
        #expect(!batches.contains(removals[0]), "the oldest removal was kept past the limit")
    }

    /// Past its cap the log drops the oldest removals whole, as History does: an entry cut in part would read as
    /// all that was refused.
    @Test func dropsTheOldestRemovalsWhole() async throws {
        let directory = try TemporaryDirectory()
        let log = RefusalLog(url: directory.url.appending(path: "refusals.json"))
        let oldest = (0..<3_000).map { failure("/Users/me/oldest-\($0)", .lastCopy) }
        let older = (0..<2_000).map { failure("/Users/me/older-\($0)", .lastCopy) }

        await log.add(oldest, source: "Oldest", tool: "duplicates", date: .now.addingTimeInterval(-120))
        await log.add(older, source: "Older", tool: "duplicates", date: .now.addingTimeInterval(-60))
        await log.add([failure("/Users/me/new", .notPermitted)], source: "New", tool: "space")

        let records = try #require(await log.load().records)
        #expect(records.count == 2_001)
        #expect(Set(records.map(\.source)) == ["Older", "New"])
        #expect(await log.load().noLongerListed == 1)
    }

    @Test func readsUnchangedRefusalsWithoutDecodingThemAgain() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "refusals.json")
        let refused = (0..<(RefusalLog.maximumRecords - 1)).map { failure("/Users/me/item-\($0)", .lastCopy) }
        await RefusalLog(url: url).add(refused, source: "Old", tool: "duplicates")
        let app = RefusalLog(url: url)

        let first = await app.processorTimeToLoad()
        let again = await app.processorTimeToLoad()
        await RefusalLog(url: url).add([failure("/Users/me/new", .notPermitted)], source: "Tool", tool: "space")
        let afterAnotherWriter = await app.load().records

        #expect(again < first / 10, "read in \(first), then in \(again)")
        #expect(afterAnotherWriter?.count == RefusalLog.maximumRecords)
        #expect(afterAnotherWriter?.contains { $0.source == "Tool" } == true)
    }

    /// The file is Peel's, but any process the user runs can rewrite it.
    @Test func aRowThatMakesNoSenseCostsThatRowAlone() async throws {
        let directory = try TemporaryDirectory()
        let url = try directory.directory("Peel").appending(path: "refusals.json")
        let good = """
            {"id":"\(UUID().uuidString)","url":"file:///Users/me/a","reason":"last-copy",\
            "date":"2026-09-20T10:00:00Z","source":"Editor","tool":"applications"}
            """
        try Data("[\(good), {\"id\":\"not a uuid\"}]".utf8).write(to: url)

        let outcome = await RefusalLog(url: url).load()

        #expect(outcome.records?.map(\.reason) == ["last-copy"])
        guard case .damaged(let setAside) = outcome.problem else { Issue.record("no damage reported"); return }
        #expect(setAside.lastPathComponent.contains("damaged"))
        #expect(
            try FileManager.default.contentsOfDirectory(
                atPath: url.deletingLastPathComponent().path(percentEncoded: false)
            ).contains { $0.contains("damaged") },
            "the file it could not read was thrown away"
        )
    }

    @Test func aDamagedRecordIsSaidUntilPeelQuits() async throws {
        let directory = try TemporaryDirectory()
        let url = try directory.directory("Peel").appending(path: "refusals.json")
        try Data("[{\"id\":\"not a uuid\"}]".utf8).write(to: url)
        let log = RefusalLog(url: url)

        let first = await log.load()
        let second = await log.load()

        guard case .damaged(let setAside) = first.problem else { Issue.record("no damage reported"); return }
        #expect(second.problem == .damaged(setAside: setAside), "the copy set aside is the only trace of it")
    }

    @Test func aReasonMacOSGaveIsWordedInTheReadersLanguage() async throws {
        let directory = try TemporaryDirectory()
        let log = RefusalLog(url: directory.url.appending(path: "Peel/refusals.json"))
        let item = URL(filePath: "/Volumes/Old/report.pdf")
        let error = SystemError(domain: NSPOSIXErrorDomain, code: Int(EROFS))
        let romanian = TrashFailure.Reason.failed("Operația nu a putut fi efectuată. Sistem de fișiere doar citire")
        await log.add([TrashFailure(url: item, reason: romanian, error: error)], source: "Editor", tool: "applications")

        let record = try #require(await RefusalLog(url: log.url).load().records?.first)

        #expect(record.error == error)
        #expect(record.failureReason == .failed(error.description(of: item)))
        #expect(record.failureReason != romanian, "read in the words of the process that wrote it")
    }

    @Test func aReasonWrittenWithoutItsCodeReadsAsWritten() async throws {
        let directory = try TemporaryDirectory()
        let log = RefusalLog(url: directory.url.appending(path: "Peel/refusals.json"))
        await log.add([failure("/Users/me/a", .failed("disk full"))], source: "Editor", tool: "applications")

        #expect(try #require(await log.load().records?.first).failureReason == .failed("disk full"))
    }

    @Test func forgetsTheDamageOnceItsCopyIsGone() async throws {
        let directory = try TemporaryDirectory()
        let url = try directory.directory("Peel").appending(path: "refusals.json")
        try Data("[{\"id\":\"not a uuid\"}]".utf8).write(to: url)
        let log = RefusalLog(url: url)
        guard case .damaged(let setAside) = await log.load().problem else { Issue.record("no damage reported"); return }

        try FileManager.default.removeItem(at: setAside)

        #expect(await log.load().problem == nil, "Show in Finder would lead nowhere")
    }

    @Test(.permissionsHold) func saysARefusalItCouldNotWriteUntilOneIsWritten() async throws {
        let directory = try TemporaryDirectory()
        let log = RefusalLog(url: try directory.directory("Peel").appending(path: "refusals.json"))
        try directory.setPermissions(0o500, of: "Peel")
        defer { try? directory.setPermissions(0o700, of: "Peel") }

        await log.add([failure("/Users/me/a", .lastCopy)], source: "Editor", tool: "applications")
        let opened = await log.load()
        try directory.setPermissions(0o700, of: "Peel")
        await log.add([failure("/Users/me/b", .lastCopy)], source: "Editor", tool: "applications")

        let refusedWrite = SystemError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)
        #expect(
            opened.problem == .couldNotRecord(.failed(refusedWrite)),
            "opening History read the old file and cleared it unseen"
        )
        #expect(await log.load().problem == nil)
    }

    @Test(.permissionsHold) func startsOverARecordItCannotRead() async throws {
        let directory = try TemporaryDirectory()
        let url = try directory.directory("Peel").appending(path: "refusals.json")
        try Data("[]".utf8).write(to: url)
        try directory.setPermissions(0, of: url)

        let log = RefusalLog(url: url)

        #expect(await log.startOver() == .started)
        let read = await log.load()
        #expect(read.records == [] && read.problem == nil)
        let kept = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path())
        #expect(kept.contains { $0.hasPrefix("refusals-damaged-") }, "the file it could not read was not kept")
    }

    @Test func startsNothingOverWhileTheListCanBeRead() async throws {
        let directory = try TemporaryDirectory()
        let url = try directory.directory("Peel").appending(path: "refusals.json")
        try Data("[]".utf8).write(to: url)

        #expect(await RefusalLog(url: url).startOver() == .notNeeded)
        #expect(DamagedFile.copies(of: url) == [])
    }

    private func first(_ count: Int, of ends: AsyncStream<String>, within limit: Duration) async -> [String]? {
        await withTaskGroup(of: [String]?.self) { group in
            group.addTask {
                var seen: [String] = []
                for await end in ends {
                    seen.append(end)
                    if seen.count == count { return seen }
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    @Test func aRefusalWrittenWhileTheListIsClearedWaitsForItAndIsKept() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Trash")
        let url = try directory.directory("Peel").appending(path: "refusals.json")
        let log = RefusalLog(url: url)
        let failure = TrashFailure(url: URL(filePath: "/org.example/refused"), reason: .notPermitted)
        await log.add([failure], source: "Probe", tool: "applications")
        let (reached, reach) = AsyncStream<Void>.makeStream()
        let (released, release) = AsyncStream<Void>.makeStream()
        let service = TrashService(
            environment: SearchEnvironment(homeDirectory: directory.url, rootDirectory: directory.url),
            runningJobs: {
                reach.yield()
                for await _ in released { break }
                return []
            }
        ) { url in
            let destination = folder.appending(path: UUID().uuidString + " " + url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
        let (ends, end) = AsyncStream<String>.makeStream()

        Task { end.yield(await log.clear(through: service) ? "cleared" : "not cleared") }
        for await _ in reached { break }
        Task {
            let problem = await log.add([failure], source: "Probe", tool: "applications")
            end.yield(problem == nil ? "added" : "not added")
        }
        try await Task.sleep(for: .milliseconds(200))
        release.yield()

        let both = try #require(
            await first(2, of: ends, within: .seconds(120)), "the clear and the refusal stopped each other"
        )
        #expect(Set(both) == ["cleared", "added"])
        #expect(await log.load().records?.count == 1)
    }

    @Test func clearMovesTheCopiesItSetAsideToo() async throws {
        let directory = try TemporaryDirectory()
        let (service, folder) = try trash(in: directory)
        let url = try directory.directory("Peel").appending(path: "refusals.json")
        try Data("[]".utf8).write(to: url)
        try Data("[]".utf8).write(to: url.deletingLastPathComponent().appending(path: "refusals-damaged-2026-10-01-090000.json"))

        #expect(await RefusalLog(url: url).clear(through: service))

        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path()).count == 2)
    }

    /// The file is the only copy of what was refused, so when it cannot be read it is never written over.
    @Test(.permissionsHold) func whatCannotBeReadIsKept() async throws {
        let directory = try TemporaryDirectory()
        let url = try directory.directory("Peel").appending(path: "refusals.json")
        try Data("[]".utf8).write(to: url)
        try directory.setPermissions(0, of: url)
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o644],
                ofItemAtPath: url.path(percentEncoded: false)
            )
        }

        let problem = await RefusalLog(url: url)
            .add([failure("/Users/me/a", .lastCopy)], source: "Editor", tool: "applications")
        let outcome = await RefusalLog(url: url).load()

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path(percentEncoded: false))
        #expect(try Data(contentsOf: url) == Data("[]".utf8), "an unreadable record was written over")
        let closed = FileProblem.failed(SystemError(domain: NSPOSIXErrorDomain, code: Int(EACCES)))
        #expect(problem == .unreadable(closed))
        #expect(outcome.problem == .unreadable(closed) && outcome.records == nil)
    }

    /// A refusal that could not be written down is said, rather than lost without a word.
    @Test(.permissionsHold) func saysWhenWhatWasRefusedCouldNotBeWritten() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Peel")
        try directory.setPermissions(0o500, of: "Peel")
        defer { try? directory.setPermissions(0o700, of: "Peel") }

        let problem = await RefusalLog(url: folder.appending(path: "refusals.json"))
            .add([failure("/Users/me/a", .lastCopy)], source: "Editor", tool: "applications")

        let refusedWrite = SystemError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)
        #expect(problem == .couldNotRecord(.failed(refusedWrite)))
    }

    /// A record in a folder that cannot be searched may be there, so it is not called cleared.
    @Test func aRecordItCannotReachIsNotClearedAway() async throws {
        let directory = try TemporaryDirectory()
        let url = try directory.directory("Peel").appending(path: "refusals.json")
        try Data("[]".utf8).write(to: url)
        try directory.setPermissions(0o600, of: "Peel")
        defer { try? directory.setPermissions(0o755, of: "Peel") }

        #expect(await RefusalLog(url: url).clear(through: try trash(in: directory).service) == false)
    }

    @Test func clearMovesTheRecordToTheTrash() async throws {
        let directory = try TemporaryDirectory()
        let (service, folder) = try trash(in: directory)
        let log = RefusalLog(url: directory.url.appending(path: "Peel/refusals.json"))
        await log.add([failure("/Users/me/a", .lastCopy)], source: "Editor", tool: "applications")

        #expect(await log.clear(through: service))
        #expect(await log.load().records?.isEmpty == true)
        let trashed = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        #expect(trashed.count == 1)
        #expect(await RefusalLog(url: try #require(trashed.first)).load().records?.map(\.source) == ["Editor"])
        #expect(await log.clear(through: service), "forgetting what is already forgotten is no failure")
    }

    @Test func clearNeverMovesAFolderInThePlaceOfTheFile() async throws {
        let directory = try TemporaryDirectory()
        let (service, folder) = try trash(in: directory)
        let url = directory.url.appending(path: "Peel/refusals.json")
        try directory.file("Peel/refusals.json/kept.txt", contents: Data("work".utf8))

        #expect(await RefusalLog(url: url).clear(through: service) == false)
        #expect(FileManager.default.fileExists(atPath: url.appending(path: "kept.txt").path(percentEncoded: false)))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).isEmpty)

        let copy = try #require(DamagedFile.setAside(url))
        #expect(await RefusalLog(url: url).holdsNothing())
        #expect(await RefusalLog(url: url).clear(through: service))
        #expect(FileManager.default.fileExists(atPath: copy.appending(path: "kept.txt").path(percentEncoded: false)))
    }

    private static let everyReason: [TrashFailure.Reason] = [
        .guarded(nil), .changedSinceScan, .changeNotKnown, .claimedSinceScan, .lastCopy, .notTheSameBytes,
        .keptCopyNotRead,
        .notPermitted, .needsAnAdministrator, .needsAPermission, .locked, .folderLocked, .needsHelper,
        .movedWithoutATrace, .somethingElseMoved(named: "x 2"), .historyUnreadable,
        .historyCannotBeWritten(.folderNotWritable(URL(filePath: "/Users/me/Library/Application Support/Peel/"))),
        .peelRemovesItself, .heldOpen(by: ["Figma Agent", "java"]), .heldOpenByAJob(by: ["Figma Agent", "java"]),
        .heldOpenWithoutADockIcon(by: ["jetbrainsd"]), .peelRunsFromIt,
        .heldByAnotherAccount(by: ["CtxHelper"]), .openForAnotherUser(by: ["Spotify"]), .heldByABuildTool(by: ["Gradle"]),
        .inUseAsAnInputSource, .inUseByMacOS(by: ["geod", "appleaccountd"]), .attachedDiskImage, .failed("x"),
    ] + GuardRefusal.allCases.map { .guarded($0) }

    /// A record stores its reason as a word, not a sentence, so a later version of Peel can still read it.
    @Test func everyReasonHasAWordOfItsOwn() {
        let reasons = Self.everyReason

        #expect(Set(reasons.map(\.name)).count == reasons.count)
        #expect(reasons.allSatisfy { !$0.name.contains(" ") })
        #expect(reasons.filter { $0.detail != nil }.count == 10)
    }

    /// History words a refusal from the reason it stored, so every word leads back to its reason, and a word a
    /// later version wrote is read as none rather than guessed at.
    @Test func everyReasonReadsBackFromItsWord() {
        for reason in Self.everyReason {
            #expect(TrashFailure.Reason(name: reason.name, detail: reason.detail) == reason)
        }
        #expect(TrashFailure.Reason(name: "a-word-from-later", detail: nil) == nil)
    }

    /// A refusal recorded before Peel kept the guard's reason reads as one whose reason is not known.
    @Test func anOldRefusalOfTheGuardStillReads() {
        #expect(TrashFailure.Reason(name: "protected-location", detail: nil) == .guarded(nil))
    }

    @Test func whyHistoryCouldNotBeWrittenReadsBack() {
        let peel = URL(filePath: "/Users/me/Library/Application Support/Peel/")
        let journal = peel.appending(path: "removals.journal")
        let problems: [HistoryWriteProblem] = [
            .folderNotWritable(peel), .diskFull(free: 1_000, needed: 1_000_002), .freeSpaceNotKnown(peel),
            .journalUnreadable(journal), .journalNotWritable(journal), .lockClosed(peel.appending(path: "removals.json.lock")),
            .aLink(journal),
        ]
        for problem in problems {
            let reason = TrashFailure.Reason.historyCannotBeWritten(problem)
            #expect(TrashFailure.Reason(name: reason.name, detail: reason.detail) == reason)
        }
        #expect(TrashFailure.Reason(name: "history-cannot-be-written", detail: nil) == .historyCannotBeWritten(nil))
    }

    /// What one removal refused shares a batch and its source, so History shows it as one entry, in the words of
    /// the source Peel named.
    @Test func oneRemovalsRefusalsShareABatch() async throws {
        let directory = try TemporaryDirectory()
        let log = RefusalLog(url: directory.url.appending(path: "Peel/refusals.json"))

        await log.add([failure("/Users/me/a", .lastCopy), failure("/Users/me/b", .lastCopy)], source: "Duplicates", sourceKey: "tool", tool: "duplicates")
        await log.add([failure("/Users/me/c", .notPermitted)], source: "Editor", tool: "applications")

        let records = try #require(await log.load().records)
        let first = records.filter { $0.source == "Duplicates" }
        #expect(first.count == 2)
        #expect(Set(first.map(\.batch)).count == 1)
        #expect(first.allSatisfy { $0.batch != nil && $0.sourceKey == "tool" })
        #expect(records.first { $0.source == "Editor" }?.batch != first.first?.batch)
        #expect(records.first { $0.source == "Editor" }?.sourceKey == nil)
    }

    /// What one removal of several tools' selections refused is one entry with a part for each tool, in the order
    /// they were refused.
    @Test func aRemovalFromSeveralToolsHasARefusalPartForEach() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let batch = UUID()
        let stored = """
            [{"id":"\(UUID())","batch":"\(batch)","url":"file:///Users/me/b","reason":"last-copy","date":"2026-09-20T10:00:02Z","source":"Duplicates","sourceKey":"tool","tool":"duplicates"},
             {"id":"\(UUID())","batch":"\(batch)","url":"file:///Users/me/a","reason":"not-permitted","date":"2026-09-20T10:00:00Z","source":"Xcode","tool":"developer"}]
            """
        let groups = RefusalRecord.grouped(try decoder.decode([RefusalRecord].self, from: Data(stored.utf8)))

        #expect(groups.count == 1)
        #expect(groups.first?.parts == [
            RemovalPart(source: "Xcode", sourceKey: nil, tool: "developer"),
            RemovalPart(source: "Duplicates", sourceKey: "tool", tool: "duplicates"),
        ])
    }

    /// The log keeps each refusal's time to the millisecond, so the parts of one removal, refused within a second,
    /// keep the order they moved in however often the log is written again. A log written to the second reads too.
    @Test func refusalsKeepTheOrderTheyWereRefusedInWithinASecond() async throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "refusals.json")
        let batch = UUID()
        let stored = """
            [{"id":"\(UUID())","batch":"\(batch)","url":"file:///Users/me/a","reason":"claimed-since-scan","date":"2026-09-20T10:00:00.100Z","source":"com.gone.app","tool":"orphans"},
             {"id":"\(UUID())","batch":"\(batch)","url":"file:///Users/me/b","reason":"last-copy","date":"2026-09-20T10:00:00.300Z","source":"Duplicates","sourceKey":"tool","tool":"duplicates"},
             {"id":"\(UUID())","url":"file:///Users/me/old","reason":"not-permitted","date":"2026-09-19T10:00:00Z","source":"Editor","tool":"applications"}]
            """
        try Data(stored.utf8).write(to: url)

        await RefusalLog(url: url).add([failure("/Users/me/new", .notPermitted)], source: "Editor", tool: "applications")
        let records = try #require(await RefusalLog(url: url).load().records)

        #expect(records.count == 4)
        #expect(RefusalRecord.grouped(records).first { $0.id == batch }?.parts.map(\.tool) == ["orphans", "duplicates"])
        #expect(records.contains { $0.date == ISO8601DateFormatter().date(from: "2026-09-19T10:00:00Z") })
    }

    /// History lists what was refused one removal to an entry, newest first. A record kept without a batch is an
    /// entry of its own.
    @Test func historyShowsEachRemovalsRefusalsAsOneEntry() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let batch = UUID()
        let stored = """
            [{"id":"\(UUID())","batch":"\(batch)","url":"file:///Users/me/b","reason":"last-copy","date":"2026-09-20T10:00:00Z","source":"Duplicates","sourceKey":"tool","tool":"duplicates"},
             {"id":"\(UUID())","batch":"\(batch)","url":"file:///Users/me/a","reason":"last-copy","date":"2026-09-20T10:00:01Z","source":"Duplicates","sourceKey":"tool","tool":"duplicates"},
             {"id":"\(UUID())","url":"file:///Users/me/old","reason":"not-permitted","date":"2026-09-19T10:00:00Z","source":"Editor","tool":"applications"}]
            """
        let groups = RefusalRecord.grouped(try decoder.decode([RefusalRecord].self, from: Data(stored.utf8)))

        #expect(groups.map { $0.parts.map(\.source) } == [["Duplicates"], ["Editor"]])
        #expect(groups.first?.id == batch)
        #expect(groups.first?.parts.first?.sourceKey == "tool")
        #expect(groups.first?.records.map(\.url.lastPathComponent) == ["a", "b"])
        #expect(groups.first?.date == ISO8601DateFormatter().date(from: "2026-09-20T10:00:00Z"))
        #expect(groups.last?.records.count == 1)
        #expect(groups.last?.parts == [RemovalPart(source: "Editor", sourceKey: nil, tool: "applications")])
    }
}

extension RefusalLog {
    /// Measured on the actor's own thread, where the read runs.
    fileprivate func processorTimeToLoad() -> Duration {
        processorTime { _ = loaded() }
    }
}
