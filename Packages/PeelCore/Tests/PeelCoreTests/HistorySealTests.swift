import ArgumentParser
import CryptoKit
import Foundation
@testable import PeelCommandLine
@testable import PeelCore
import Security
import Synchronization
import Testing

struct HistorySealTests {
    private let seal = HistorySeal(key: SymmetricKey(size: .bits256))

    private func record(going original: String, in directory: borrowing TemporaryDirectory) throws -> RemovalRecord {
        let trashed = try directory.file("home/.Trash/\(URL(filePath: original).lastPathComponent)", bytes: 4)
        return RemovalRecord(
            batch: UUID(),
            item: TrashedItem(originalURL: directory.url.appending(path: original), trashedURL: trashed, date: .now),
            size: 4, source: "Editor", tool: "applications"
        )
    }

    @Test func aRecordPeelSealedIsTrustedAndOneChangedSinceIsNot() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let sealed = try record(going: "home/Projects/notes.txt", in: directory).sealed(by: seal)
        let written = try JSONEncoder().encode(sealed)
        let readBack = try JSONDecoder().decode(RemovalRecord.self, from: written)

        #expect(seal.trust(of: readBack) == .sealed)
        #expect(readBack.refusalBySeal(.sealed, on: .now(), home: home) == nil)

        var text = try #require(String(data: written, encoding: .utf8))
        text = text.replacingOccurrences(of: "Projects", with: "Library\\/Containers\\/org.example.other\\/Data")
        let changed = try JSONDecoder().decode(RemovalRecord.self, from: Data(text.utf8))
        #expect(seal.trust(of: changed) == .forged)
        let confirmed: Set<GuardedPlace> = [.container("org.example.other")]
        #expect(changed.refusalBySeal(.forged, on: .now(), confirmed: confirmed, home: home) == .changedOutsidePeel)
    }

    @Test func aSealAnEarlierKeyMadeIsNoSealAndNeverAForgedOne() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let earlier = HistorySeal(key: SymmetricKey(size: .bits256))
        let kept = try record(going: "home/Projects/notes.txt", in: directory).sealed(by: earlier)
        let guarded = try record(going: "home/Documents/notes.txt", in: directory).sealed(by: earlier)

        #expect(seal.trust(of: kept) == .unsealed)
        #expect(seal.trust(of: guarded) == .unsealed)
        #expect(kept.refusalBySeal(.unsealed, on: .now(), home: home) == nil)
        #expect(guarded.refusalBySeal(.unsealed, on: .now(), home: home) == .guardedPlace(.documents))
        #expect(guarded.refusalBySeal(.unsealed, on: .now(), confirmed: [.documents], home: home) == nil)
    }

    @Test func aRecordWithoutASealGoesIntoAGuardedPlaceOnlyOnTheWordOfThePerson() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let container = try record(going: "home/Library/Containers/org.example.other/Data/notes.txt", in: directory)

        let place = GuardedPlace.container("org.example.other")
        #expect(container.refusalBySeal(.unsealed, on: .now(), home: home) == .guardedPlace(place))
        #expect(container.refusalBySeal(.unsealed, on: .now(), confirmed: [place], home: home) == nil)
        let toAnother = container.refusalBySeal(.unsealed, on: .now(), confirmed: [.documents], home: home)
        #expect(toAnother == .guardedPlace(place))
        #expect(try record(going: "home/Projects/a.txt", in: directory)
            .refusalBySeal(.unsealed, on: .now(), home: home) == nil)
        for (place, expected) in [("Desktop", GuardedPlace.desktop), ("Documents", .documents), ("Downloads", .downloads)] {
            let url = home.appending(path: "\(place)/a.txt")
            #expect(GuardedPlace(of: url, home: home) == expected)
        }
        #expect(GuardedPlace(of: home.appending(path: "Library/Mobile Documents/x"), home: home) == .iCloudDrive)
        #expect(GuardedPlace(of: home.appending(path: "Library/Group Containers/group.org.example/x"), home: home)
            == .groupContainer("group.org.example"))
    }

    /// Another name of the startup disk, as the link to it in `/Volumes` gives every path on it.
    private static let startupDisk = "/Volumes/" + (try! FileManager.default.contentsOfDirectory(atPath: "/Volumes"))
        .first { (try? FileManager.default.destinationOfSymbolicLink(atPath: "/Volumes/\($0)")) == "/" }!

    @Test func aPlaceIsAskedAboutByWhereItsPathLeadsAndNotByItsName() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let documents = try directory.directory("home/Documents")
        let data = try directory.directory("home/Library/Containers/org.example.other/Data")
        let projects = try directory.directory("home/Projects")
        for (link, folder) in [("notes", documents), ("data", data), ("elsewhere", directory.url)] {
            try FileManager.default.createSymbolicLink(at: projects.appending(path: link), withDestinationURL: folder)
        }
        let real = PathPattern.canonicalWithoutOpening(documents).path(percentEncoded: false)
        let trashed = try directory.file("home/.Trash/a.txt", bytes: 4)

        for (path, place) in [
            (projects.appending(path: "notes/a.txt").path(percentEncoded: false), GuardedPlace.documents),
            (projects.appending(path: "notes/Deep/a.txt").path(percentEncoded: false), .documents),
            (projects.appending(path: "data/a.txt").path(percentEncoded: false), .container("org.example.other")),
            ("\(Self.startupDisk)\(real)/a.txt", .documents),
        ] {
            let handwritten = RemovalRecord(
                batch: UUID(), item: TrashedItem(originalURL: URL(filePath: path), trashedURL: trashed, date: .now),
                size: 4, source: "Editor", tool: "applications"
            )
            #expect(handwritten.refusalBySeal(.unsealed, on: .now(), home: home) == .guardedPlace(place), "\(path)")
        }
        #expect(try record(going: "home/Projects/elsewhere/a.txt", in: directory)
            .refusalBySeal(.unsealed, on: .now(), home: home) == nil)
    }

    @Test func aPlaceOnADiskThatDoesNotAnswerIsKnownByItsNameAlone() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let nas = try directory.directory("home/nas")
        try FileManager.default.createSymbolicLink(
            at: nas.appending(path: "notes"), withDestinationURL: try directory.directory("home/Documents")
        )
        let places = [nas.appending(path: "notes/a.txt"), home.appending(path: "Downloads/a.txt")]
        let reached = { places.map { GuardedPlace.reached(by: $0, home: home) } }

        #expect(reached() == [.documents, .downloads])
        #expect(UnansweringDisk.mounted(at: [nas], reached) == [nil, .downloads])
    }

    @Test func aRecordIsAskedAboutThePlaceOnItsDiskItGoesBackTo() async throws {
        let directory = try TemporaryDirectory()
        let mounted = directory.url.appending(path: "Disk", directoryHint: .isDirectory)
        let disk = try await ScratchVolume(fileSystem: "APFS", mountedAt: mounted)
        let home = mounted.appending(path: "home", directoryHint: .isDirectory)
        for folder in ["Documents", ".Trash"] {
            try FileManager.default.createDirectory(at: home.appending(path: folder), withIntermediateDirectories: true)
        }
        let trashed = home.appending(path: ".Trash/notes.txt")
        try Data("note".utf8).write(to: trashed)
        let volume = try #require(DiskPlace.disk(of: trashed))
        let handwritten = RemovalRecord(
            batch: UUID(),
            item: TrashedItem(originalURL: home.appending(path: "Projects/notes.txt"), trashedURL: trashed, date: .now),
            size: 4, source: "Editor", tool: "applications",
            disk: TrashedDisk(
                volume: volume.volume, path: "home/.Trash/notes.txt", originalPath: "home/Documents/notes.txt"
            )
        )

        #expect(handwritten.refusalBySeal(.unsealed, on: .now(), home: home) == .guardedPlace(.documents))
        withExtendedLifetime(disk) {}
    }

    @Test func anItemPeelCannotCheckGoesIntoNoGuardedPlaceWhateverItsFolderIsCalled() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let documents = try directory.directory("home/Documents")
        let projects = try directory.directory("home/Projects")
        try FileManager.default.createSymbolicLink(
            at: projects.appending(path: "notes"), withDestinationURL: documents
        )
        // The folder's whole name, so nothing on the way is missing and made outside the test's own folder.
        let real = PathPattern.canonicalWithoutOpening(documents).path(percentEncoded: false)
        var info = stat()
        try #require(stat(real, &info) == 0)
        let service = TrashService(environment: SearchEnvironment(
            homeDirectory: home, rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        ))

        for folder in [
            projects.appending(path: "notes").path(percentEncoded: false), "\(Self.startupDisk)\(real)",
            "/System/Volumes/Data\(real)", "/.nofollow\(real)", "/.resolve/0\(real)",
            "/.vol/\(info.st_dev)/\(info.st_ino)",
        ] {
            let trashed = try directory.file("home/.Trash/a.txt", bytes: 4)
            let item = TrashedItem(originalURL: URL(filePath: "\(folder)/a.txt"), trashedURL: trashed, date: .now)
            let unchecked = UncheckedItems([item])

            let answer = await service.restore([item], unchecked: unchecked)
            // The rule alone, without what else keeps an item out of such a folder.
            #expect(throws: (any Error).self, "\(folder)") {
                try TrashService.putBack(item) { held in
                    let place = GuardedPlace(of: held, home: PathPattern.canonicalWithoutOpening(home))
                    return unchecked.refusal(of: item, into: place, home: home)
                }
            }

            #expect(answer.failures.first != .some(nil), "\(folder)")
            #expect(trashed.isThere, "\(folder)")
            #expect(!documents.appending(path: "a.txt").isThere, "\(folder)")
        }

        let trashed = try directory.file("home/.Trash/a.txt", bytes: 4)
        let item = TrashedItem(originalURL: projects.appending(path: "notes/a.txt"), trashedURL: trashed, date: .now)
        let allowed = await service.restore([item], unchecked: UncheckedItems([item], confirmed: [.documents]))
        #expect(allowed.failures == [nil])
        #expect(documents.appending(path: "a.txt").isThere)
        let another = try directory.file("home/.Trash/b.txt", bytes: 4)
        let other = TrashedItem(originalURL: projects.appending(path: "b.txt"), trashedURL: another, date: .now)
        #expect(await service.restore([other], unchecked: UncheckedItems([other])).failures == [nil])
    }

    @Test func aLinkPutOnThePathSinceTheMoveIsAskedAboutEvenForARecordPeelWrote() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let documents = try directory.directory("home/Documents")
        let moved = try record(going: "home/Library/Caches/Maker/data.txt", in: directory).sealed(by: seal)
        try directory.directory("home/Library/Caches")
        try FileManager.default.createSymbolicLink(
            at: home.appending(path: "Library/Caches/Maker"), withDestinationURL: documents
        )
        let service = TrashService(environment: SearchEnvironment(
            homeDirectory: home, rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        ))

        #expect(seal.trust(of: moved) == .sealed)
        #expect(moved.refusalBySeal(.sealed, on: .now(), home: home) == .guardedPlace(.documents))
        #expect(await service.restore([moved.trashedItem]).failures == [.guardedPlace(.documents)], "as Undo asks")
        #expect(!documents.appending(path: "data.txt").isThere)

        #expect(moved.refusalBySeal(.sealed, on: .now(), confirmed: [.documents], home: home) == nil)
        let allowed = await service.restore([moved.trashedItem], unchecked: UncheckedItems(confirmed: [.documents]))
        #expect(allowed.failures == [nil])
        let named = try record(going: "home/Documents/notes.txt", in: directory)
        #expect(named.refusalBySeal(.sealed, on: .now(), home: home) == nil)
        #expect(await service.restore([named.trashedItem]).failures == [nil])
    }

    @Test func aPlaceIsNamedWhicheverWayTheHomeIsWritten() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        for folder in ["Documents", "Downloads"] { try directory.directory("disk/someone/\(folder)") }
        try FileManager.default.createSymbolicLink(
            at: home, withDestinationURL: directory.url.appending(path: "disk/someone")
        )
        let service = TrashService(environment: SearchEnvironment(
            homeDirectory: home, rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
        ))

        for written in ["disk/someone/Documents/found.txt", "home/Documents/listed.txt"] {
            let moved = try record(going: written, in: directory)
            #expect(moved.refusalBySeal(.sealed, on: .now(), home: home) == nil, "\(written)")
            #expect(moved.refusalBySeal(.unsealed, on: .now(), home: home) == .guardedPlace(.documents), "\(written)")
            #expect(await service.restore([moved.trashedItem]).failures == [nil], "\(written)")
        }
        try FileManager.default.createSymbolicLink(
            at: home.appending(path: "Projects"), withDestinationURL: home.appending(path: "Downloads")
        )
        let led = try record(going: "disk/someone/Projects/led.txt", in: directory)
        #expect(await service.restore([led.trashedItem]).failures == [.guardedPlace(.downloads)])
    }

    @Test func onlyAJournalLinePeelSealedComesBackAsARecordPeelVouchesFor() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let moved = TrashedItem(
            originalURL: directory.url.appending(path: "home/Projects/a.txt"),
            trashedURL: try directory.file("home/.Trash/a.txt", bytes: 1), date: .now
        )
        let ended = try endedProcess()
        try await HistorySeal.$standIn.withValue(seal) {
            journal.note([moved], batch: UUID(), by: ended)
            let records = try #require(await RemovalLog(url: history).load().records)
            #expect(records.map { seal.trust(of: $0) } == [.sealed])
        }
    }

    @Test func aJournalLineChangedSinceItWasSealedGivesARecordThatStaysForged() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let journal = RemovalJournal(beside: history)
        let moved = TrashedItem(
            originalURL: directory.url.appending(path: "home/Projects/a.txt"),
            trashedURL: try directory.file("home/.Trash/a.txt", bytes: 1), date: .now
        )
        let ended = try endedProcess()
        try await HistorySeal.$standIn.withValue(seal) {
            journal.note([moved], batch: UUID(), by: ended)
            let lines = try String(contentsOf: journal.url, encoding: .utf8)
            try lines.replacingOccurrences(of: "Projects", with: "Documents")
                .write(to: journal.url, atomically: true, encoding: .utf8)

            let records = try #require(await RemovalLog(url: history).load().records)
            #expect(records.map { seal.trust(of: $0) } == [.forged])
        }
    }

    @Test func theSealCoversWhatPutBackReadsOfARecord() throws {
        let covered = try fieldsUnderTheSeal(
            of: written("tide", 5).sealed(by: seal), changedAsIn: written("ferry", 7), trust: seal.trust(of:)
        )
        #expect(covered == [
            "id", "batch", "originalURL", "trashedURL", "disk", "date", "identity", "replacedBy", "stoppedJob",
        ])
    }

    @Test func theSealCoversWhatPutBackReadsOfALineOfTheJournal() throws {
        func line(_ name: String, _ number: Int) throws -> RemovalJournal.Entry {
            RemovalJournal.Entry(
                writer: RemovalJournal.Writer(pid: 100 + Int32(number), started: 1), batch: UUID(),
                item: try trashed(name, number), record: try written(name, number),
                part: RemovalPart(source: name, sourceKey: name, tool: name), disk: disk(name), size: Int64(number),
                sharedStorage: number == 5, isBeforeTheMove: number == 5
            )
        }
        var tide = try line("tide", 5)
        tide.seal = seal.seal(tide)

        let ferry = try line("ferry", 7)
        #expect(try fieldsUnderTheSeal(of: tide, changedAsIn: ferry, trust: seal.trust(of:)) == ["batch", "item", "disk"])
        let ofTheItem = try fieldsUnderTheSeal(of: tide.item, changedAsIn: ferry.item) { item in
            var changed = tide
            changed.item = item
            return seal.trust(of: changed)
        }
        #expect(ofTheItem == ["originalURL", "trashedURL", "date", "identity", "stoppedJob", "replacedBy"])
    }

    private func trashed(_ name: String, _ number: Int) throws -> TrashedItem {
        func identity(_ inode: Int) throws -> TrashedItem.Identity {
            let written = Data(#"{"inode": \#(inode), "birth": 6}"#.utf8)
            return try JSONDecoder().decode(TrashedItem.Identity.self, from: written)
        }
        return TrashedItem(
            originalURL: URL(filePath: "/Users/someone/Projects/\(name)"),
            trashedURL: URL(filePath: "/Users/someone/.Trash/\(name)"),
            date: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(number)), identity: try identity(number),
            stoppedJob: "org.example.\(name)", replacedBy: try identity(number + 100)
        )
    }

    private func disk(_ name: String) -> TrashedDisk {
        TrashedDisk(volume: name, path: ".Trashes/501/\(name)", originalPath: name)
    }

    private func written(_ name: String, _ number: Int) throws -> RemovalRecord {
        RemovalRecord(
            batch: UUID(), item: try trashed(name, number), size: Int64(number), source: name, sourceKey: name,
            tool: name, sharedStorage: number == 5, disk: disk(name)
        )
    }

    /// The fields of `sealed` whose change to what `other` holds there breaks the seal. Every field has to hold
    /// something, so a new one is weighed here too.
    private func fieldsUnderTheSeal<Value: Codable>(
        of sealed: Value, changedAsIn other: Value, trust: (Value) -> HistorySeal.Trust
    ) throws -> Set<String> {
        func fields(_ value: Value) throws -> [String: Any] {
            try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
        }
        let (mine, others) = (try fields(sealed), try fields(other))
        #expect(mine.keys.sorted() == Mirror(reflecting: sealed).children.compactMap(\.label).sorted())
        return Set(try mine.keys.filter { field in
            guard field != "seal" else { return false }
            var changed = mine
            changed[field] = others[field]
            let read = try JSONDecoder().decode(Value.self, from: JSONSerialization.data(withJSONObject: changed))
            return trust(read) == .forged
        })
    }

    /// A process that has ended, which no running process can be taken for.
    private func endedProcess() throws -> RemovalJournal.Writer {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()
        return RemovalJournal.Writer(pid: process.processIdentifier, started: 1)
    }

    /// A read of the key that answers `seal` only once `open` is called, as a Keychain waiting for the person does.
    private func pendingReading(
        answering seal: HistorySeal
    ) -> (reading: HistorySeal.Reading, open: @Sendable () -> Void) {
        let gate = DispatchSemaphore(value: 0)
        let reading = HistorySeal.Reading()
        reading.allow {
            gate.wait()
            return seal
        }
        return (reading, { gate.signal() })
    }

    @Test func aRecordAddedBeforeTheKeyAnswersWaitsAndIsSealed() async throws {
        let directory = try TemporaryDirectory()
        let log = RemovalLog(url: directory.url.appending(path: "Peel/removals.json"))
        let added = try record(going: "home/Projects/notes.txt", in: directory)
        let (reading, open) = pendingReading(answering: seal)

        let records = await HistorySeal.$reading.withValue(reading) {
            async let outcome = log.add([added])
            try? await Task.sleep(for: .milliseconds(200))
            open()
            return await outcome.records
        }

        #expect(try #require(records).map { seal.trust(of: $0) } == [.sealed])
    }

    @Test func aJournalLineTakenInBeforeTheKeyAnswersWaitsAndIsSealed() async throws {
        let directory = try TemporaryDirectory()
        let history = directory.url.appending(path: "Peel/removals.json")
        let moved = TrashedItem(
            originalURL: directory.url.appending(path: "home/Projects/a.txt"),
            trashedURL: try directory.file("home/.Trash/a.txt", bytes: 1), date: .now
        )
        let ended = try endedProcess()
        HistorySeal.$standIn.withValue(seal) { RemovalJournal(beside: history).note([moved], batch: UUID(), by: ended) }
        let (reading, open) = pendingReading(answering: seal)

        let records = await HistorySeal.$reading.withValue(reading) {
            async let outcome = RemovalLog(url: history).load()
            try? await Task.sleep(for: .milliseconds(200))
            open()
            return await outcome.records
        }

        #expect(try #require(records).map { seal.trust(of: $0) } == [.sealed])
    }

    @Test func aLineWrittenAtAMoveBeforeTheKeyAnswersWaitsAndIsSealed() async throws {
        let directory = try TemporaryDirectory()
        let journal = RemovalJournal(beside: directory.url.appending(path: "Peel/removals.json"))
        let file = try directory.file("home/Library/Caches/org.example.cache/data")
        let trash = try directory.directory("home/.Trash")
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home"), rootDirectory: directory.url.appending(path: "root")
            ),
            journal: journal
        ) { url in
            let target = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }
        let (reading, open) = pendingReading(answering: seal)

        let moved = await HistorySeal.$reading.withValue(reading) {
            async let result = service.trash([file])
            try? await Task.sleep(for: .milliseconds(200))
            open()
            return await result
        }

        #expect(moved.trashed.count == 1)
        let lines = journal.entries().filter { $0.isBeforeTheMove != true }
        #expect(!lines.isEmpty)
        #expect(lines.map { seal.trust(of: $0) }.allSatisfy { $0 == .sealed })
    }

    @Test func theKeyIsAskedOfTheLoginKeychainAlone() throws {
        let login = try #require(KeychainKey.loginKeychain)
        let added = KeychainKey.adding(SymmetricKey(size: .bits256), to: login)

        #expect(path(of: login).hasSuffix("/Library/Keychains/login.keychain-db"))
        #expect(KeychainKey.asking(login)[kSecMatchSearchList as String] as? [SecKeychain] == [login])
        #expect(CFEqual(added[kSecUseKeychain as String] as CFTypeRef, login))
    }

    @Test func theKeyIsDeletedWhereAPeelPutItAndNowhereElse() throws {
        let deleting = try #require(KeychainKey.deleting)
        let asked = try #require(deleting[kSecMatchSearchList as String] as? [SecKeychain])

        #expect(Set(asked) == Set([KeychainKey.loginKeychain, KeychainKey.defaultKeychain].compactMap(\.self)))
        #expect(CFEqual(deleting[kSecMatchLimit as String] as CFTypeRef, kSecMatchLimitAll))
    }

    @diagnose(DeprecatedDeclaration, as: ignored, reason: "Nothing newer says where a keychain kept in a file is")
    private func path(of keychain: SecKeychain) -> String {
        var length = UInt32(PATH_MAX)
        var path = [CChar](repeating: 0, count: Int(length))
        guard SecKeychainGetPath(keychain, &length, &path) == errSecSuccess else { return "" }
        return String(decoding: path.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    @Test func theKeyIsReadOnceAndOnlyWhereItIsAllowed() async {
        let reads = Reads()
        let gate = DispatchSemaphore(value: 0)
        let reading = HistorySeal.Reading()
        await reading.answered()
        for _ in 0..<2 {
            reading.allow {
                reads.add()
                gate.wait()
                return HistorySeal(key: SymmetricKey(size: .bits256))
            }
            reading.start()
        }
        #expect(reading.seal == nil)

        gate.signal()
        await reading.answered()

        #expect(reading.seal != nil)
        #expect(reads.value == 1)
    }

    @Test(arguments: ["Library/Containers/org.example.other/Data", "Projects/link"])
    func peelPutsNothingBackIntoAGuardedPlaceWithoutAskingFirst(folder: String) async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        let data = try directory.directory("home/Library/Containers/org.example.other/Data")
        try FileManager.default.createSymbolicLink(
            at: try directory.directory("home/Projects").appending(path: "link"), withDestinationURL: data
        )
        let handwritten = try record(going: "home/\(folder)/notes.txt", in: directory)
        let log = RemovalLog(url: directory.url.appending(path: "Peel/removals.json"))
        _ = await log.add([handwritten])
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: home, rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ),
            moveToTrash: { _ in throw CocoaError(.fileWriteUnknown) }
        )

        let collected = Output.Collected()
        let command = try #require(
            try PeelCommand.parseAsRoot(["restore", String(handwritten.batch.uuidString.prefix(8)), "-y"])
                as? RestoreCommand
        )
        await Output.$collected.withValue(collected) {
            try? await command.run(in: log, using: service)
        }

        #expect(handwritten.trashedURL.isThere)
        #expect(!data.appending(path: "notes.txt").isThere)
        #expect((collected.output + collected.notes).contains("which macOS guards"), "\(collected.notes)")
    }
}

private final class Reads: Sendable {
    private let count = Mutex(0)

    func add() { count.withLock { $0 += 1 } }

    var value: Int { count.withLock { $0 } }
}
