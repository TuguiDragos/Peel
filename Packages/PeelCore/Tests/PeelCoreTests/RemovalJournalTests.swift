import Foundation
@testable import PeelCommandLine
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

struct RemovalJournalTests {
    /// An item that moved at a time with more than milliseconds in it, as every real move has.
    private func item(
        _ name: String,
        in directory: borrowing TemporaryDirectory,
        at date: Date = Date(timeIntervalSince1970: 1_800_000_000.002_07)
    ) -> TrashedItem {
        TrashedItem(
            originalURL: directory.url.appending(path: "home/Library/Caches/\(name)"),
            trashedURL: directory.url.appending(path: "home/.Trash/\(name)"),
            date: date
        )
    }

    /// A process that has ended, which no running process can be taken for.
    private func endedProcess() throws -> RemovalJournal.Writer {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()
        return RemovalJournal.Writer(pid: process.processIdentifier, started: 1)
    }

    private func service(
        in directory: borrowing TemporaryDirectory,
        journal: RemovalJournal,
        moveToTrash: @escaping @Sendable (URL) throws -> URL
    ) -> TrashService {
        TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home"),
                rootDirectory: directory.url.appending(path: "root")
            ),
            journal: journal,
            moveToTrash: moveToTrash
        )
    }

    @Test func anItemWhoseLineCantReachTheDriveStays() async throws {
        let directory = try TemporaryDirectory()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let file = try directory.file("home/Library/Caches/org.example.cache/data")
        let trash = try directory.directory("home/.Trash")
        let service = service(in: directory, journal: journal) { url in
            let target = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }
        let flushes = Mutex<[Bool]>([])

        let result = await RemovalJournal.$flushStandIn.withValue({ acrossDrives in
            flushes.withLock { $0.append(acrossDrives) }
            return false
        }) {
            await service.trash([file], usingHelperFor: [])
        }

        #expect(result.trashed.isEmpty)
        #expect(file.isThere)
        #expect(flushes.withLock { $0 } == [false])
        #expect(journal.entries().isEmpty, "the line of a move that never went stayed behind")
    }

    @Test func anItemMovesOnlyOnceItsLineIsAheadOfTheMove() async throws {
        let directory = try TemporaryDirectory()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let file = try directory.file("home/Library/Caches/org.example.cache/data")
        let trash = try directory.directory("home/.Trash")
        let flushes = Mutex<[Bool]>([])
        let service = service(in: directory, journal: journal) { url in
            #expect(flushes.withLock { $0 } == [false], "the line before the move reaches the drive first")
            let target = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }

        let result = await RemovalJournal.$flushStandIn.withValue({ acrossDrives in
            flushes.withLock { $0.append(acrossDrives) }
            return true
        }) {
            await service.trash([file], usingHelperFor: [])
        }

        #expect(result.trashed.map(\.originalURL) == [file])
    }

    /// Between the rename and the line written after it, a process watching the Trash asks whether what arrived is
    /// Peel's: the line written before the move, with the item's identity, already says so.
    @Test func anItemPeelIsMovingIsKnownAsPeelsOnceItIsInTheTrash() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let app = try directory.directory("home/Applications/Example.app")
        let trash = try directory.directory("home/.Trash")
        let departing = TrashedItem(
            originalURL: app, trashedURL: trash.appending(path: "Example.app"), date: .now,
            identity: .init(ofItemAt: app)
        )
        let removal = RecordedRemoval(batch: UUID(), part: RemovalPart(source: "Example", sourceKey: nil, tool: "applications"))
        let journal = RemovalJournal(beside: history)
        #expect(journal.note([departing], batch: removal.batch, recordedAs: removal, beforeTheMove: true) == .written)
        let landed = trash.appending(path: "Example 2.app")
        try FileManager.default.moveItem(at: app, to: landed)

        let places = await RemovalLog(url: history).placesInTheTrash()

        #expect(places.contains(PathPattern.comparablePath(of: landed)), "Watch the Trash takes an app Peel is moving for one you threw away")
    }

    @Test func anAppPeelCouldNotMoveIsYoursOnceYouThrowItAway() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let app = try directory.directory("home/Applications/Example.app")
        let trash = try directory.directory("home/.Trash")
        let service = service(in: directory, journal: journal) { _ in throw CocoaError(.fileWriteNoPermission) }

        let result = await service.trash([app], usingHelperFor: [])
        try FileManager.default.moveItem(at: app, to: trash.appending(path: "Example.app"))

        #expect(result.failures.map(\.reason) == [.notPermitted])
        #expect(journal.entries().isEmpty, "the line of a move that failed stayed behind")
        #expect(await RemovalLog(url: history).placesInTheTrash().isEmpty, "Watch the Trash takes it for one Peel moved")
    }

    @Test func anItemThatLeftItsPlaceInAMoveThatFailedKeepsItsLine() async throws {
        let directory = try TemporaryDirectory()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let file = try directory.file("home/Library/Caches/org.example.cache/data")
        let elsewhere = directory.url.appending(path: "elsewhere")
        let service = service(in: directory, journal: journal) { url in
            try FileManager.default.moveItem(at: url, to: elsewhere)
            throw CocoaError(.fileWriteUnknown)
        }

        let result = await service.trash([file], usingHelperFor: [])

        #expect(result.trashed.isEmpty)
        #expect(journal.entries().map(\.item.originalURL) == [file], "its line is how it reaches History")
    }

    @Test func whatTheHelperLeftInPlaceLeavesNoLineUnlessItMayStillMoveIt() async throws {
        let directory = try TemporaryDirectory()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let items = try ["refused", "unanswered", "kept"].map {
            try directory.file("home/Library/Caches/org.example.\($0)/cache.db").deletingLastPathComponent()
        }
        let staging = try directory.directory("staging")
        let answers = [
            "org.example.refused": HelperRefusal.notAuthorized.rawValue,
            "org.example.kept": HelperRefusal.keptByTheHelper.rawValue,
        ]
        let service = { (moveThroughHelper: @escaping TrashService.MoveThroughHelper) in
            TrashService(
                environment: SearchEnvironment(
                    homeDirectory: directory.url.appending(path: "home"),
                    rootDirectory: directory.url.appending(path: "root")
                ),
                moveThroughHelper: moveThroughHelper,
                journal: journal,
                moveToTrash: { _ in throw CocoaError(.fileWriteNoPermission) }
            )
        }
        let answering = service(answered { urls in
            try? FileManager.default.moveItem(at: items[2], to: staging.appending(path: "kept"))
            return TrashResult(failures: urls.map {
                TrashFailure(url: $0, reason: .failed(answers[$0.lastPathComponent] ?? ""))
            })
        })
        let silent = service { urls in
            let failures = urls.map { TrashFailure(url: $0, reason: .failed("The helper went quiet.")) }
            return PrivilegedHelper.Moved(result: TrashResult(failures: failures), request: .unanswered)
        }

        let refusedAndKept = await answering.trash([items[0], items[2]], usingHelperFor: [items[0], items[2]])
        let lost = await silent.trash([items[1]], usingHelperFor: [items[1]])

        #expect(refusedAndKept.failures.count + lost.failures.count == 3)
        #expect(Set(journal.entries().map(\.item.originalURL)) == [items[1], items[2]])
    }

    /// A removal cut short by a quit or a crash left what it moved in the journal: the next read of History takes it
    /// in, as an interrupted removal, and the journal lets it go.
    @Test func aRemovalCutShortIsInHistoryTheNextTimeItIsRead() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let moved = item("com.example.app", in: directory)
        journal.note([moved], batch: UUID(), by: try endedProcess())

        let records = try #require(await RemovalLog(url: history).load().records)

        #expect(records.map(\.trashedURL) == [moved.trashedURL])
        #expect(records.first?.sourceKey == "interrupted")
        #expect(records.first?.size == nil)
        #expect(journal.entries().isEmpty)
    }

    @Test func aNameHoldingEveryCharacterComesBackFromTheJournalWhole() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let name = String(String.UnicodeScalarView((1...255).compactMap(Unicode.Scalar.init).filter { $0 != "/" }))
        let moved = item(name, in: directory)
        journal.note([moved], batch: UUID(), by: try endedProcess())

        let records = try #require(await RemovalLog(url: history).load().records)

        #expect(records.map(\.originalURL) == [moved.originalURL])
        #expect(records.map(\.trashedURL) == [moved.trashedURL])
    }

    /// The helper may move an item after Peel stopped waiting for it.
    @Test func aRefusalThatTheHelperMayStillMoveGoesOnceHistoryHasTheMove() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let moved = item("org.example.moved", in: directory)
        let stayed = item("org.example.stayed", in: directory)
        journal.note([moved], batch: UUID(), by: try endedProcess())
        let refusals = RefusalLog(url: RefusalLog.url(beside: history))
        let unanswered = { (item: TrashedItem) in
            TrashFailure(url: item.originalURL, reason: .failed(PrivilegedHelper.mayStillMove))
        }
        await refusals.add([unanswered(moved)], source: "Example", tool: "", date: moved.date.addingTimeInterval(-60))
        await refusals.add(
            [unanswered(moved), unanswered(stayed)], source: "Example", tool: "", date: moved.date.addingTimeInterval(120)
        )

        _ = await RemovalLog(url: history).load()

        let left = try #require(await refusals.load().records)
        #expect(left.count == 2)
        #expect(left.contains { $0.url == stayed.originalURL })
        #expect(left.contains { $0.url == moved.originalURL && $0.date < moved.date })
    }

    @Test func aPassStoppedBetweenPartsStaysOneRemoval() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let first = try directory.file("home/Library/Caches/com.example.one/cache.db").deletingLastPathComponent()
        let second = try directory.file("home/Library/Caches/com.example.two/cache.db").deletingLastPathComponent()
        let service = service(in: directory, journal: journal) { url in
            directory.url.appending(path: "home/.Trash/\(url.lastPathComponent)")
        }
        let batch = UUID()
        let developer = RemovalPart(source: "npm", sourceKey: nil, tool: "developer")
        let space = RemovalPart(source: "App Caches", sourceKey: "space.appCaches", tool: "space")
        let firstMoved = await RecordedRemoval.$current.withValue(RecordedRemoval(batch: batch, part: developer)) {
            await service.trash([first])
        }
        _ = await RemovalLog(url: history).add(developer.records(of: firstMoved, sizes: [:], batch: batch))
        _ = await RecordedRemoval.$current.withValue(RecordedRemoval(batch: batch, part: space)) {
            await service.trash([second])
        }

        let left = journal.entries()
        #expect(Set(left.map(\.item.originalURL)) == [second], "the first part's lines stayed once History had it")
        #expect(Set(left.map(\.batch)) == [batch])
        #expect(Set(left.map(\.part)) == [space])
        // The process stops before it records the second part.
        journal.forget(Set(left))
        let ended = try endedProcess()
        for entry in left {
            let recorded = RecordedRemoval(batch: entry.batch, part: try #require(entry.part))
            journal.note(
                [entry.item], batch: entry.batch, recordedAs: recorded, beforeTheMove: entry.isBeforeTheMove == true,
                by: ended
            )
        }

        let records = try #require(await RemovalLog(url: history).load().records)
        let removals = RemovalRecord.grouped(records)
        #expect(removals.count == 1, "the part that stopped came back as a removal of its own")
        #expect(removals.first?.parts == [developer, space])
    }

    @Test func aRemovalCutShortKeepsTheSizesItsPageMeasured() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let measured = try directory.file("home/Library/Caches/com.example.one/cache.db").deletingLastPathComponent()
        let shared = try directory.file("home/Library/Caches/com.example.two/cache.db").deletingLastPathComponent()
        let service = service(in: directory, journal: journal) { url in
            directory.url.appending(path: "home/.Trash/\(url.lastPathComponent)")
        }
        let part = RemovalPart(source: "App Caches", sourceKey: "space.appCaches", tool: "space")
        let recorded = RecordedRemoval(batch: UUID(), part: part, sizes: [measured: 4_000], sharingStorage: [shared])
        _ = await RecordedRemoval.$current.withValue(recorded) { await service.trash([measured, shared]) }

        // The process stops before it records the part.
        let left = journal.entries()
        journal.forget(Set(left))
        let ended = try endedProcess()
        for entry in left {
            journal.note(
                [entry.item], batch: entry.batch, recordedAs: recorded, beforeTheMove: entry.isBeforeTheMove == true,
                by: ended
            )
        }

        let records = try #require(await RemovalLog(url: history).load().records)
        let byPlace = Dictionary(uniqueKeysWithValues: records.map { ($0.originalURL.lastPathComponent, $0) })
        #expect(byPlace["com.example.one"]?.size == 4_000)
        #expect(byPlace["com.example.two"]?.size == nil)
        #expect(byPlace["com.example.two"]?.sharedStorage == true)
        #expect(byPlace["com.example.one"]?.sharedStorage == nil)
    }

    @Test func aMakersFolderLeftEmptyIsJournaledAsFreeingNothing() async throws {
        let directory = try TemporaryDirectory()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let product = try directory.file("home/Library/Application Support/Example/Notes/notes.db")
            .deletingLastPathComponent()
        let trash = try directory.directory("home/.Trash")
        let service = service(in: directory, journal: journal) { url in
            let target = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }
        let app = InstalledApp(url: URL(filePath: "/Applications/Notes.app"), bundleIdentifier: "org.example.notes", name: "Notes")
        let part = RemovalPart(source: "Notes", sourceKey: nil, tool: "applications")
        let recorded = RecordedRemoval(batch: UUID(), part: part, sizes: [product: 2_000])

        let result = await RecordedRemoval.$current.withValue(recorded) {
            await service.trash(
                apps: [], thenFiles: { _ in [product] }, usingHelperFor: [], lettingTheirProgramsRun: [],
                emptiedFoldersNamed: MakersFolders.names(of: [app])
            )
        }

        #expect(result.emptied.map(\.lastPathComponent) == ["Example"])
        let sizes = Dictionary(
            uniqueKeysWithValues: journal.entries().filter { $0.isBeforeTheMove != true }.map {
                ($0.item.originalURL.lastPathComponent, $0.size)
            }
        )
        #expect(sizes["Notes"] == .some(2_000))
        #expect(sizes["Example"] == .some(0))
    }

    /// While the process that moved an item still runs, it records the item itself, in its own words: a read of
    /// History meanwhile, from the app or from `peel`, leaves the journal alone.
    @Test func aRemovalStillUnderWayIsLeftToRecordItself() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let moved = item("com.example.app", in: directory)
        journal.note([moved], batch: UUID(), by: .current)

        #expect(await RemovalLog(url: history).load().records?.isEmpty == true)
        #expect(journal.entries().count == 1)

        let record = RemovalRecord(batch: UUID(), item: moved, size: 10, source: "Editor", tool: "applications")
        _ = await RemovalLog(url: history).add([record])

        #expect(journal.entries().isEmpty, "History recorded the item and the journal kept it")
    }

    @Test func historyIsOnTheDriveBeforeTheJournalLetsGo() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let moved = item("com.example.app", in: directory)
        journal.note([moved], batch: UUID(), by: .current)
        let flushed = Mutex<[(path: String, waiting: Int)]>([])
        let log = RemovalLog(url: history) { path in
            flushed.withLock { $0.append((path, journal.entries().count)) }
            return true
        }

        let record = RemovalRecord(batch: UUID(), item: moved, size: 10, source: "Editor", tool: "applications")
        _ = await log.add([record])
        _ = await log.remove([record.id])

        #expect(flushed.withLock { $0.map(\.path) } == [history.path(percentEncoded: false)])
        #expect(flushed.withLock { $0.first?.waiting } == 1, "the journal let the item go before History was on the drive")
    }

    @Test func historyIsOnTheDriveBeforeTheJournalLetsGoOfARemovalCutShort() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        journal.note([item("com.example.app", in: directory)], batch: UUID(), by: try endedProcess())
        let flushed = Mutex<[Int]>([])
        let log = RemovalLog(url: history) { _ in
            flushed.withLock { $0.append(journal.entries().count) }
            return true
        }

        _ = await log.load()

        #expect(flushed.withLock { $0 } == [1], "the journal let the item go before History was on the drive")
        #expect(journal.entries().isEmpty)
    }

    @Test func aRemovalCutShortStaysInTheJournalWhileHistoryIsNotOnTheDrive() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let moved = item("com.example.app", in: directory)
        journal.note([moved], batch: UUID(), by: try endedProcess())
        let log = RemovalLog(url: history) { _ in false }

        let first = await log.load()
        let second = await log.load()

        #expect(journal.entries().count == 1)
        #expect(first.records?.count == 1)
        #expect(second.records?.count == 1, "it was taken in twice")
    }

    @Test func nothingMovesWhileTheJournalCannotBeWritten() throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        try FileManager.default.createDirectory(at: journal.url, withIntermediateDirectories: true)

        #expect(RemovalLog.writeProblem(at: history) == .journalUnreadable(journal.url))
        #expect(journal.historyWriteProblem == .journalUnreadable(journal.url))
    }

    @Test func aJournalThatCannotBeReadIsKeptAsideAndSaid() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        try FileManager.default.createDirectory(at: journal.url, withIntermediateDirectories: true)

        let outcome = await RemovalLog(url: history).load()

        guard case .journalSetAside(let aside) = outcome.problem else {
            Issue.record("nothing said: \(String(describing: outcome.problem))")
            return
        }
        #expect(aside.isThere)
        #expect(journal.url.isMissing)
        #expect(RemovalLog.writeProblem(at: history) == nil)
        #expect(outcome.problem?.summary == "Peel could not read its record of a removal under way, so it kept it as \(Output.plain(Output.path(aside))). If a removal was cut short, what it moved is in the Trash but is not listed in History.")
    }

    @Test func aJournalThatCannotBeReadIsKeptAsideWithoutReadingHistory() async throws {
        let directory = try TemporaryDirectory()
        let history = try directory.file("Peel/removals.json", contents: Data("[]".utf8))
        let journal = RemovalJournal(beside: history)
        try FileManager.default.createDirectory(at: journal.url, withIntermediateDirectories: true)

        let problem = await RemovalLog(url: history).setAsideAnUnreadableJournal()

        guard case .journalSetAside(let aside) = problem else {
            Issue.record("nothing said: \(String(describing: problem))")
            return
        }
        #expect(aside.isThere)
        #expect(journal.url.isMissing)
        #expect(RemovalLog.writeProblem(at: history) == nil)
    }

    @Test(.permissionsHold) func aJournalThisAccountCannotWriteIsNamed() throws {
        let directory = try TemporaryDirectory()
        let history = try directory.file("Peel/removals.json", contents: Data("[]".utf8))
        let journal = RemovalJournal(beside: history)
        _ = try directory.file("Peel/removals.journal", contents: Data())
        try directory.setPermissions(0o444, of: "Peel/removals.journal")
        defer { try? directory.setPermissions(0o644, of: "Peel/removals.journal") }

        #expect(RemovalLog.writeProblem(at: history) == .journalNotWritable(journal.url))
    }

    @Test(.permissionsHold) func aLockThisAccountCannotOpenIsNamed() throws {
        let directory = try TemporaryDirectory()
        let history = try directory.file("Peel/removals.json", contents: Data("[]".utf8))
        for name in ["removals.json.lock", "removals.journal.lock"] {
            let lock = try directory.file("Peel/\(name)", contents: Data())
            try directory.setPermissions(0o000, of: "Peel/\(name)")
            defer { try? directory.setPermissions(0o600, of: "Peel/\(name)") }

            #expect(RemovalLog.writeProblem(at: history) == .lockClosed(lock), "\(name)")
        }
    }

    @Test(.permissionsHold) func nothingMovesWhileHistorysLockCannotBeOpened() async throws {
        let directory = try TemporaryDirectory()
        let history = try directory.file("Peel/removals.json", contents: Data("[]".utf8))
        let lock = try directory.file("Peel/removals.json.lock", contents: Data())
        try directory.setPermissions(0o000, of: "Peel/removals.json.lock")
        defer { try? directory.setPermissions(0o600, of: "Peel/removals.json.lock") }
        let file = try directory.file("home/Library/Caches/org.example.cache/data")
        let trash = try directory.directory("home/.Trash")
        let service = service(in: directory, journal: RemovalJournal(beside: history)) { url in
            let target = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }

        let result = await service.trash([file], usingHelperFor: [])

        #expect(result.trashed.isEmpty)
        #expect(result.failures.map(\.reason) == [.historyCannotBeWritten(.lockClosed(lock))])
        #expect(file.isThere)
    }

    @Test func anItemPutBackLeavesTheJournal() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "home/Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let trash = try directory.directory("home/.Trash")
        let file = try directory.file("home/Library/Caches/com.example.app/file", bytes: 10)
        let folder = file.deletingLastPathComponent()
        let service = service(in: directory, journal: journal) { url in
            let destination = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }

        let moved = await service.trash([folder])
        let item = try #require(moved.trashed.first)
        #expect(Set(journal.entries().map(\.item.originalURL)) == [folder])

        #expect(await service.restore(item) == nil)

        #expect(journal.entries().isEmpty, "it would come back as a removal whose items are no longer in the Trash")
    }

    @Test func anItemsDiskIsTheOneItMovedOn() throws {
        let directory = try TemporaryDirectory()
        let disk = try JSONDecoder().decode(
            TrashedDisk.self, from: Data(#"{"volume": "ABC", "path": ".Trashes/501/file"}"#.utf8)
        )
        let entry = RemovalJournal.Entry(
            writer: .current, batch: UUID(), item: item("com.example.app", in: directory), disk: disk
        )

        #expect(entry.recordToTakeIn.disk == disk)
    }

    /// An item History already has is never recorded twice, as when a process wrote History and stopped before it
    /// could let the journal go.
    @Test func anItemHistoryHasIsNotRecordedAgain() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let moved = item("com.example.app", in: directory)
        let record = RemovalRecord(batch: UUID(), item: moved, size: 10, source: "Editor", tool: "applications")
        _ = await RemovalLog(url: history).add([record])
        journal.note([moved], batch: UUID(), by: try endedProcess())

        let records = try #require(await RemovalLog(url: history).load().records)

        #expect(records.map(\.id) == [record.id])
        #expect(journal.entries().isEmpty)
    }

    /// What a line written before a move says of an item, with the item where `landed` puts it.
    private func leaving(
        _ name: String, in directory: borrowing TemporaryDirectory, landing landed: (URL, URL) throws -> Void
    ) throws -> TrashedItem {
        let original = try directory.file("home/Library/Caches/\(name)", bytes: 10)
        let trash = try directory.directory("home/.Trash")
        let item = TrashedItem(
            originalURL: original, trashedURL: trash.appending(path: name), date: .now,
            identity: .init(ofItemAt: original)
        )
        try landed(original, trash)
        return item
    }

    @Test func aLineWrittenBeforeAMoveFindsTheItemUnderTheNameItsTrashGaveIt() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let renamed = directory.url.appending(path: "home/.Trash/\(TrashMover.name("com.example.app", attempt: 2))")
        let item = try leaving("com.example.app", in: directory) { original, trash in
            try directory.file("home/.Trash/com.example.app", bytes: 3)
            try FileManager.default.moveItem(at: original, to: renamed)
        }
        journal.note([item], batch: UUID(), beforeTheMove: true, by: try endedProcess())

        let records = try #require(await RemovalLog(url: history).load().records)

        #expect(records.map(\.trashedURL.lastPathComponent) == [renamed.lastPathComponent])
        #expect(records.map(\.originalURL) == [item.originalURL])
        #expect(journal.entries().isEmpty)
    }

    @Test func aLineWrittenBeforeAMoveFindsTheItemUnderItsInodeOnceTenNamesAreTaken() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let item = try leaving("com.example.app", in: directory) { original, trash in
            for attempt in 1...10 {
                try Data().write(to: trash.appending(path: TrashMover.name("com.example.app", attempt: attempt)))
            }
            let opened = try OpenItem.at(original.path(percentEncoded: false)).get()
            _ = try TrashMover.move(opened, into: DirectoryHandle.at(trash.path(percentEncoded: false)).get()).get()
        }
        journal.note([item], batch: UUID(), beforeTheMove: true, by: try endedProcess())

        let records = try #require(await RemovalLog(url: history).load().records)

        let inode = try #require(item.identity?.inode)
        #expect(records.map(\.trashedURL.lastPathComponent) == ["com.example \(inode).app"])
    }

    @Test func aLineWrittenBeforeAMoveOfAnItemThatStayedOrLeftTheTrashIsLetGo() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let stayed = try leaving("com.example.stayed", in: directory) { original, trash in
            try FileManager.default.linkItem(at: original, to: trash.appending(path: "com.example.stayed"))
        }
        let gone = try leaving("com.example.gone", in: directory) { original, _ in
            try FileManager.default.moveItem(at: original, to: directory.url.appending(path: "elsewhere"))
            try directory.file("home/.Trash/com.example.gone", bytes: 10)
        }
        journal.note([stayed, gone], batch: UUID(), beforeTheMove: true, by: try endedProcess())

        let records = try #require(await RemovalLog(url: history).load().records)

        #expect(records.isEmpty)
        #expect(journal.entries().isEmpty)
    }

    @Test func anItemHistoryHasIsNotTakenInAgainFromTheLineWrittenBeforeItMoved() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let item = try leaving("com.example.app", in: directory) { original, trash in
            try FileManager.default.moveItem(at: original, to: trash.appending(path: "com.example.app"))
        }
        let landed = TrashedItem(
            originalURL: item.originalURL, trashedURL: item.trashedURL, date: .now, identity: item.identity
        )
        let record = RemovalRecord(batch: UUID(), item: landed, size: 10, source: "Editor", tool: "applications")
        _ = await RemovalLog(url: history).add([record])
        journal.note([item], batch: record.batch, beforeTheMove: true, by: try endedProcess())

        let records = try #require(await RemovalLog(url: history).load().records)

        #expect(records.map(\.id) == [record.id])
        #expect(journal.entries().isEmpty)
    }

    @Test func aLineWrittenBeforeAMoveWaitsForItsDiskWhenAnotherHasItsName() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let known = try directory.file("known", bytes: 10)
        let disk = "/Volumes/\(try AppMemoryTests.startupDisksName())"
        var line = RemovalJournal.Entry(
            writer: try endedProcess(), batch: UUID(),
            item: TrashedItem(
                originalURL: URL(filePath: disk + "/org.example.missing/Example"),
                trashedURL: URL(filePath: disk + "/.Trashes/\(getuid())/Example"), date: .now,
                identity: .init(ofItemAt: known)
            )
        )
        line.disk = TrashedDisk(volume: UUID().uuidString, path: ".Trashes/\(getuid())/Example", originalPath: "org.example.missing/Example")
        line.isBeforeTheMove = true
        journal.write([line])

        let records = try #require(await RemovalLog(url: history).load().records)

        #expect(records.isEmpty)
        #expect(journal.entries().count == 1)
    }

    @Test func aLineWrittenBeforeAMoveKnowsTheDiskTheItemLeavesFrom() async throws {
        let directory = try TemporaryDirectory()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let disk = try await ScratchVolume(fileSystem: "HFS+", mountedAt: directory.url.appending(path: "Disk"))
        let file = disk.url.appending(path: "Example")
        try Data("x".utf8).write(to: file)
        let volume = try #require(try disk.url.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString)
        let leaving = TrashedItem(
            originalURL: file, trashedURL: disk.url.appending(path: ".Trashes/\(getuid())/Example"), date: .now,
            identity: .init(ofItemAt: file)
        )

        journal.note([leaving], batch: UUID(), beforeTheMove: true)

        let line = try #require(journal.entries().first)
        #expect(line.disk?.volume == volume)
        #expect(line.disk?.path == ".Trashes/\(getuid())/Example")
        #expect(line.disk?.originalPath == "Example")
    }

    @Test func takesBackTheLineOfAMoveThatFoundNothingWhateverStandsAtTheNameSince() async throws {
        let directory = try TemporaryDirectory()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let swapped = try directory.directory("home/Library/Caches/org.example.swap")
        let aside = directory.url.appending(path: "aside")
        let service = service(in: directory, journal: journal) { url in
            try FileManager.default.moveItem(at: url, to: aside)
            throw POSIXError(.ENOENT)
        }

        _ = await service.trash([swapped], usingHelperFor: [])
        try FileManager.default.createSymbolicLink(at: swapped, withDestinationURL: directory.url)

        #expect(journal.entries().isEmpty, "the line of a move that found nothing stayed behind")
    }

    @Test func anItemWithBothItsLinesComesBackOnce() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let item = try leaving("com.example.app", in: directory) { original, trash in
            try FileManager.default.moveItem(at: original, to: trash.appending(path: "com.example.app"))
        }
        let batch = UUID()
        let ended = try endedProcess()
        journal.note([item], batch: batch, beforeTheMove: true, by: ended)
        journal.note([item], batch: batch, by: ended)

        let records = try #require(await RemovalLog(url: history).load().records)

        #expect(records.map(\.originalURL) == [item.originalURL])
        #expect(journal.entries().isEmpty)
    }

    @Test func aLineWrittenBeforeAMoveOnADiskNotConnectedWaitsForIt() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let known = try directory.file("known", bytes: 10)
        let item = TrashedItem(
            originalURL: URL(filePath: "/Volumes/org.example.Missing/Example"),
            trashedURL: URL(filePath: "/Volumes/org.example.Missing/.Trashes/\(getuid())/Example"),
            date: .now, identity: .init(ofItemAt: known)
        )
        journal.note([item], batch: UUID(), beforeTheMove: true, by: try endedProcess())

        let records = try #require(await RemovalLog(url: history).load().records)

        #expect(records.isEmpty)
        #expect(journal.entries().count == 1)
    }

    /// An older record at the same places, an item that moved there before and has left the Trash since, is
    /// another item: the one that moved now is still recorded.
    @Test func anOlderItemAtTheSamePlacesIsAnotherItem() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let older = item("com.example.app", in: directory)
        _ = await RemovalLog(url: history).add([RemovalRecord(batch: UUID(), item: older, size: 10, source: "Editor", tool: "applications")])
        let newer = item("com.example.app", in: directory, at: older.date.addingTimeInterval(86_400))
        journal.note([newer], batch: UUID(), by: try endedProcess())

        let records = try #require(await RemovalLog(url: history).load().records)

        #expect(records.count == 2)
        #expect(records.contains { $0.sourceKey == "interrupted" && LogTime.text(for: $0.date) == LogTime.text(for: newer.date) })
    }

    /// Each item is written down as soon as it has moved, before the next one moves and before the service returns,
    /// so a stop at any point loses no more than the item moving then.
    @Test func theServiceWritesDownEachItemAsItMoves() async throws {
        let directory = try TemporaryDirectory()
        let first = try directory.file("home/Library/Caches/com.example.one/cache.db").deletingLastPathComponent()
        let second = try directory.file("home/Library/Caches/com.example.two/cache.db").deletingLastPathComponent()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let written = Mutex<[[String]]>([])
        let service = service(in: directory, journal: journal) { url in
            let lines = journal.entries().map {
                $0.item.originalURL.lastPathComponent + ($0.isBeforeTheMove == true ? " before" : " after")
            }
            written.withLock { $0.append(lines) }
            return directory.url.appending(path: "home/.Trash/\(url.lastPathComponent)")
        }

        let result = await service.trash([first, second])

        #expect(result.trashed.count == 2)
        #expect(written.withLock { $0 } == [
            ["com.example.one before"], ["com.example.one before", "com.example.one after", "com.example.two before"],
        ], "an item moved with no line, or before the one ahead of it was written down")
        let after = journal.entries().filter { $0.isBeforeTheMove != true }
        #expect(Set(after.map(\.item.trashedURL)) == Set(result.trashed.map(\.trashedURL)))
    }

    private func movingService(
        in directory: borrowing TemporaryDirectory, journal: RemovalJournal
    ) throws -> TrashService {
        let trash = try directory.directory("home/.Trash")
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
            rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        )
        let removalGuard = RemovalGuard(environment: environment)
        return TrashService(environment: environment, journal: journal) { url in
            try TrashService.moveToSystemTrash(url, trash: { _ in trash }, refusal: removalGuard.refusal(of:))
        }
    }

    @Test(.permissionsHold) func nothingMovesOnceTheJournalCanNoLongerBeWritten() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Peel")
        let journal = RemovalJournal(beside: folder.appending(path: "removals.json"))
        let files = try (1...3).map { try directory.file("home/Library/Caches/Example/\($0).txt") }
        let service = try movingService(in: directory, journal: journal)
        let path = folder.path(percentEncoded: false)

        let result = await service.trash(files, refusing: { _ in
            chmod(path, 0o500)
            return nil
        })
        chmod(path, 0o700)

        #expect(result.trashed.isEmpty)
        #expect(result.failures.map(\.url) == files)
        #expect(result.failures.allSatisfy { if case .historyCannotBeWritten = $0.reason { true } else { false } })
        #expect(files.allSatisfy { !$0.isMissing })
    }

    @Test(.permissionsHold) func whatMovesBeforeTheJournalClosesIsWrittenDownAndNothingMovesAfter() async throws {
        let directory = try TemporaryDirectory()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let files = try (1...3).map { try directory.file("home/Library/Caches/Example/\($0).txt") }
        let service = try movingService(in: directory, journal: journal)
        let asked = Mutex(0)

        let result = await service.trash(files, refusing: { _ in
            if asked.withLock({ $0 += 1; return $0 }) == 2 { chmod(journal.url.path(percentEncoded: false), 0o400) }
            return nil
        })
        chmod(journal.url.path(percentEncoded: false), 0o600)

        #expect(result.trashed.map(\.originalURL) == [files[0]])
        #expect(result.failures.map(\.url) == [files[1], files[2]])
        #expect(Set(journal.entries().map(\.item.originalURL)) == [files[0]])
    }

    @Test(.permissionsHold) func noRequestGoesToTheHelperWhileTheJournalCannotTakeIt() async throws {
        let directory = try TemporaryDirectory()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let mine = try directory.file("home/Library/Caches/com.example.mine/cache.db").deletingLastPathComponent()
        let helpers = try (1...2).map {
            try directory.file("home/Library/Caches/com.example.root\($0)/cache.db").deletingLastPathComponent()
        }
        let asked = Mutex(0)
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home"),
                rootDirectory: directory.url.appending(path: "root")
            ),
            moveThroughHelper: answered { urls in
                asked.withLock { $0 += 1 }
                return TrashResult(trashed: urls.map {
                    TrashedItem(originalURL: $0, trashedURL: directory.url.appending(path: "home/.Trash/\($0.lastPathComponent)"), date: .now)
                })
            },
            journal: journal,
            moveToTrash: { url in
                chmod(journal.url.path(percentEncoded: false), 0o400)
                return directory.url.appending(path: "home/.Trash/\(url.lastPathComponent)")
            }
        )

        let result = await service.trash([mine] + helpers, usingHelperFor: Set(helpers))
        chmod(journal.url.path(percentEncoded: false), 0o600)

        #expect(asked.withLock { $0 } == 0, "a request went to the helper with nothing written down")
        #expect(Set(result.failures.map(\.url)) == Set(helpers))
    }

    @Test func whatTheHelperMovesIsWrittenDownAfterEachRequest() async throws {
        let directory = try TemporaryDirectory()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let items = try (0...HelperRequest.maximumItems).map {
            try directory.file("home/Library/Caches/com.example.app\($0)/cache.db").deletingLastPathComponent()
        }
        let written = Mutex<[(before: Int, after: Int)]>([])
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home"),
                rootDirectory: directory.url.appending(path: "root")
            ),
            moveThroughHelper: answered { urls in
                let before = journal.entries().filter { $0.isBeforeTheMove == true }.count
                written.withLock { $0.append((before, journal.entries().count - before)) }
                return TrashResult(trashed: urls.map {
                    TrashedItem(
                        originalURL: $0,
                        trashedURL: directory.url.appending(path: "home/.Trash/\($0.lastPathComponent)"),
                        date: .now
                    )
                })
            },
            journal: journal,
            moveToTrash: { _ in throw CocoaError(.fileWriteNoPermission) }
        )

        let result = await service.trash(items, usingHelperFor: Set(items))

        #expect(result.trashed.count == items.count)
        #expect(written.withLock { $0.map(\.before) } == [HelperRequest.maximumItems, items.count])
        #expect(written.withLock { $0.map(\.after) } == [0, HelperRequest.maximumItems], "a request went before the last answer was written down")
        #expect(journal.entries().filter { $0.isBeforeTheMove != true }.count == items.count)
    }

    /// While History cannot be read nothing moves, since what moved could not be listed for Put Back. An item the
    /// guard refuses keeps that reason, and Peel's own files, which History never lists, still go.
    @Test(.permissionsHold) func nothingMovesWhileHistoryCannotBeRead() async throws {
        let directory = try TemporaryDirectory()
        let history = try directory.file("home/Library/Application Support/Peel/removals.json", contents: Data("[]".utf8))
        try directory.setPermissions(0, of: "home/Library/Application Support/Peel/removals.json")
        defer { try? directory.setPermissions(0o644, of: "home/Library/Application Support/Peel/removals.json") }
        let item = try directory.file("home/Library/Caches/com.example.app/cache.db").deletingLastPathComponent()
        let keychains = try directory.directory("home/Library/Keychains")
        let moved = Mutex<[URL]>([])
        let service = service(in: directory, journal: RemovalJournal(beside: history)) { url in
            moved.withLock { $0.append(url) }
            return directory.url.appending(path: "home/.Trash/\(url.lastPathComponent)")
        }

        #expect(service.refusal(of: item) == .historyUnreadable)
        #expect(service.refusal(of: keychains) == .guarded(.protectedLocation))
        let result = await service.trash([item, keychains])
        let throughTheHelper = await service.trash([item], usingHelperFor: [item])

        #expect(moved.withLock { $0 }.isEmpty)
        #expect(result.failures.map(\.reason) == [.historyUnreadable, .guarded(.protectedLocation)])
        #expect(throughTheHelper.failures.map(\.reason) == [.historyUnreadable])
        #expect(await service.trashOwnFiles([item]).trashed.count == 1, "Peel's own files waited for History")
    }

    @Test func aRemovalHistoryCouldNotRecordComesBackAsWhatItWas() async throws {
        let directory = try TemporaryDirectory()
        let history = try directory.file("home/Library/Application Support/Peel/removals.json", contents: Data("[]".utf8))
        let journal = RemovalJournal(beside: history)
        let moved = item("com.example.app", in: directory)
        journal.note([moved], batch: UUID(), by: try endedProcess())
        let record = RemovalRecord(batch: UUID(), item: moved, size: 512, source: "Xcode", tool: "developer")
        let path = history.path(percentEncoded: false)
        #expect(chflags(path, UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(path, 0) }

        #expect(await RemovalLog(url: history).add([record]).records == nil)
        chflags(path, 0)
        let taken = try #require(await RemovalLog(url: history).load().records?.first)

        #expect(taken.source == "Xcode" && taken.tool == "developer" && taken.size == 512)
    }

    @Test(.permissionsHold) func nothingMovesWhileHistoryCannotBeWritten() async throws {
        let directory = try TemporaryDirectory()
        let history = try directory.file("home/Library/Application Support/Peel/removals.json", contents: Data("[]".utf8))
        try directory.setPermissions(0o555, of: "home/Library/Application Support/Peel")
        defer { try? directory.setPermissions(0o755, of: "home/Library/Application Support/Peel") }
        let item = try directory.file("home/Library/Caches/com.example.app/cache.db").deletingLastPathComponent()
        let moved = Mutex<[URL]>([])
        let service = service(in: directory, journal: RemovalJournal(beside: history)) { url in
            moved.withLock { $0.append(url) }
            return directory.url.appending(path: "home/.Trash/\(url.lastPathComponent)")
        }

        let folder = history.deletingLastPathComponent()
        let refusal = TrashFailure.Reason.historyCannotBeWritten(.folderNotWritable(folder))
        #expect(service.refusalOfEveryMove == refusal)
        let result = await service.trash([item])

        #expect(moved.withLock { $0 }.isEmpty)
        #expect(result.failures.map(\.reason) == [refusal])
    }

    @Test func historyNeedsRoomForTheCopyItsWriteMakes() throws {
        let directory = try TemporaryDirectory()
        let history = try directory.file("Peel/removals.json", contents: Data("[]".utf8))

        #expect(RemovalLog.writeProblem(at: history) == nil)
        #expect(RemovalLog.writeProblem(at: directory.url.appending(path: "Missing/Peel/removals.json")) == nil)
        let full = HistoryWriteProblem.diskFull(free: 1_000, needed: 1_000_002)
        #expect(RemovalLog.writeProblem(at: history, freeSpace: { _ in 1_000 }) == full)
        let folder = history.deletingLastPathComponent()
        #expect(RemovalLog.writeProblem(at: history, freeSpace: { _ in nil }) == .freeSpaceNotKnown(folder))
    }

    /// Peel's folder holds the journal, and Peel moves it last as it removes itself: that move is not written
    /// down, since History went with the folder and writing the line would make the folder again.
    @Test func theMoveOfTheFolderThatHoldsTheJournalMakesNothingAgain() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("home/Library/Application Support/Peel")
        let trash = try directory.directory("home/.Trash")
        let journal = RemovalJournal(beside: folder.appending(path: "removals.json"))
        let service = service(in: directory, journal: journal) { url in
            let landed = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: landed)
            return landed
        }

        let result = await service.trash([folder])

        #expect(result.trashed.map(\.originalURL) == [folder])
        #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)), "the folder was made again")
    }

    /// A copy of settings Peel could not finish goes to the Trash as its own file, which History never lists, so
    /// nothing is written down that would come back later as an interrupted removal.
    @Test func aCopyPeelCouldNotFinishIsNotWrittenDown() async throws {
        let directory = try TemporaryDirectory()
        let backups = try directory.directory("home/Library/Application Support/Peel/Preference Backups")
        let journal = RemovalJournal(beside: directory.url.appending(path: "home/Library/Application Support/Peel/removals.json"))
        let moved = Mutex<[URL]>([])
        let service = service(in: directory, journal: journal) { url in
            moved.withLock { $0.append(url) }
            return directory.url.appending(path: "home/.Trash/\(url.lastPathComponent)")
        }
        let app = InstalledApp(url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "com.example.app", name: "Example")
        let preferences = URL.homeDirectory.appending(path: "Library/Preferences")
        let exports = Mutex(0)

        // The first domain is copied, the second is not, so the copy is left half made.
        let saved = await PreferenceBackup.save(
            [preferences.appending(path: "com.example.app.plist"), preferences.appending(path: "com.example.app.helper.plist")],
            for: app,
            in: backups,
            through: service
        ) { arguments in
            guard arguments.first == "export", let file = arguments.last else { return .yes }
            guard exports.withLock({ $0 += 1; return $0 }) == 1 else { return .no }
            FileManager.default.createFile(atPath: file, contents: Data())
            return .yes
        }

        #expect(saved == .failed(.notExported(domain: "com.example.app.helper")))
        #expect(moved.withLock { $0.count } == 1, "the half made copy did not go to the Trash")
        #expect(journal.entries().isEmpty)
    }

    /// A line cut short, as when the disk filled up, costs only itself: the next line starts on a line of its own.
    @Test func aLineCutShortCostsOnlyItself() throws {
        let directory = try TemporaryDirectory()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let moved = item("com.example.app", in: directory)
        try FileManager.default.createDirectory(
            at: journal.url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(#"{"batch":"#.utf8).write(to: journal.url)

        journal.note([moved], batch: UUID())

        #expect(journal.entries().map(\.item.trashedURL) == [moved.trashedURL])
    }

    /// With no journal there is nothing to take in: reading it or letting lines go makes nothing on the disk.
    @Test func withNoJournalNothingIsMade() throws {
        let directory = try TemporaryDirectory()
        let folder = directory.url.appending(path: "Peel")
        let journal = RemovalJournal(beside: folder.appending(path: "removals.json"))

        #expect(journal.entries().isEmpty)
        journal.forget([item("com.example.app", in: directory)])

        #expect(!FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)))
    }

    /// Every place in the Trash Peel put something, from any process: what History records and what a removal under
    /// way has written down so far, as long as that item is still there.
    @Test func knowsWhatPeelPutInTheTrashFromAnyProcess() async throws {
        let directory = try TemporaryDirectory()
        let log = RemovalLog(url: directory.url.appending(path: "Peel/removals.json"))
        let recorded = try directory.directory("Trash/Recorded.app")
        let underWay = try directory.directory("Trash/UnderWay.app")
        let emptied = directory.url.appending(path: "Trash/Emptied.app")
        try directory.directory("Trash/Thrown.app")
        func item(_ trashed: URL) -> TrashedItem {
            let original = URL(filePath: "/Applications/\(trashed.lastPathComponent)")
            return TrashedItem(originalURL: original, trashedURL: trashed, date: .now)
        }
        _ = await log.add([
            RemovalRecord(batch: UUID(), item: item(recorded), size: 1, source: "Recorded", tool: "applications"),
            RemovalRecord(batch: UUID(), item: item(emptied), size: 1, source: "Emptied", tool: "applications"),
        ])
        RemovalJournal(beside: log.url).note([item(underWay)], batch: UUID(), by: .current)
        let leaving = item(directory.url.appending(path: "Trash/Thrown.app"))
        RemovalJournal(beside: log.url).note([leaving], batch: UUID(), beforeTheMove: true, by: .current)

        let places = await log.placesInTheTrash()

        #expect(places == Set([recorded, underWay].map(PathPattern.comparablePath(of:))))
    }

}
