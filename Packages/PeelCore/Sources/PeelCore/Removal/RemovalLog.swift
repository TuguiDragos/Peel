public import Foundation
internal import PeelPrivileged

/// A problem reading or writing the log, for History to show.
public enum RemovalLogProblem: Sendable, Equatable {
    /// The file could not be decoded. It was set aside under this name, and a new log was started with the rows
    /// that could be read.
    case damaged(setAside: URL)
    /// The file could not be read or set aside, so nothing new is being recorded; and why, when Peel knows.
    case unreadable(FileProblem?)
    /// The log could not be written, so the last removal is not recorded.
    case couldNotRecord(FileProblem?)
    /// The log could not be written after a Put Back or a Forget, so it still lists those records.
    case couldNotUpdate(FileProblem?)
    /// The journal of removals under way could not be read, so it was set aside under this name. History is whole,
    /// but a removal cut short that only the journal held isn't listed, though what it moved is in the Trash.
    case journalSetAside(URL)
}

/// The result of reading or changing the log. `records` is nil when the file was left
/// untouched, so the caller keeps whatever it already has on screen.
public struct RemovalLogOutcome: Sendable {
    public let records: [RemovalRecord]?
    public let problem: RemovalLogProblem?
    /// How many older removals the log no longer lists, as the totals count them.
    public let noLongerListed: Int
}

/// The record of everything Peel moved to the Trash, so History can put it back.
///
/// An actor because every change is a read-modify-write of one file: two removals at once
/// would otherwise overwrite each other. None of its methods suspend once they start, so
/// actor reentrancy cannot interleave two of them.
public actor RemovalLog {
    /// The most records the file keeps. Past this, the oldest batches are dropped whole, never in part.
    public static let maximumRecords = 20_000
    /// The largest file read as History, since any process of the user can rewrite it. Peel never writes more:
    /// records with long paths take several times what short ones do, and the oldest removals go first.
    static let maximumBytes = 64 * 1_024 * 1_024

    public nonisolated let url: URL
    public private(set) var problem: RemovalLogProblem?
    /// The records last read from the file or written to it, and the file they are in. A read of the same file,
    /// unchanged, takes them instead of decoding it again; a write by any other process changes the file.
    private var kept: (file: FileIdentity, records: [RemovalRecord])?
    /// What removals moved and have not recorded yet, item by item.
    private let journal: RemovalJournal
    /// What this process moved and couldn't record, written with the next read or change of the log that can. A
    /// process that stops before then leaves it to the journal.
    private var unrecorded: [RemovalRecord] = []
    private let totals: URL
    private let flush: @Sendable (String) -> Bool
    private let readLimit: Int

    public init(url: URL = RemovalHistory.defaultURL) {
        self.init(url: url, flush: DriveFlush.file(at:))
    }

    init(url: URL, flush: @escaping @Sendable (String) -> Bool, readLimit: Int = maximumBytes) {
        self.url = url
        journal = RemovalJournal(beside: url)
        totals = RemovalTotals.url(beside: url)
        self.flush = flush
        self.readLimit = readLimit
    }

    /// Reads the log. The read takes the lock too, because reading a damaged file sets it aside and writes back
    /// the rows that could be read. Like every read or change that takes in the journal, it waits for the key of
    /// the seal.
    public func load() async -> RemovalLogOutcome {
        await HistorySeal.answered()
        return loaded()
    }

    func loaded() -> RemovalLogOutcome {
        FileLock.whileReading(beside: url) { outcome(current()) }
    }

    /// Keeps a journal that can't be read aside, as a read of History does, so it holds no removal back, and answers
    /// the problem the log has then.
    public func setAsideAnUnreadableJournal() -> RemovalLogProblem? {
        if journal.isUnreadable { whileNoOtherProcessWrites { keepAsideAnUnreadableJournal() } }
        return problem
    }

    private func keepAsideAnUnreadableJournal() {
        if let setAside = journal.setAsideIfUnreadable() {
            note(.journalSetAside(setAside))
        }
    }

    /// The places in the Trash where an item Peel moved still is, whichever process moved it: what History records
    /// and what a removal under way has written down so far. Spelled as `PathPattern.comparablePath` spells them.
    public func placesInTheTrash() async -> Set<String> {
        await HistorySeal.answered()
        let entries = journal.entries()
        let written = entries.filter { $0.isBeforeTheMove != true }.map(\.item)
        let recorded = (loaded().records ?? []).map(\.trashedItem)
        let items = recorded + written + journal.landedBeforeTheirLine(among: entries)
        return Set(items.filter(\.isInTheTrash).map { PathPattern.comparablePath(of: $0.trashedURL) })
    }

    public func add(_ records: [RemovalRecord]) async -> RemovalLogOutcome {
        await HistorySeal.answered()
        // Only what Peel records now is sealed, never a record read back from the file, which anyone could write.
        let seal = HistorySeal.current
        let records = records.map { $0.sealed(by: seal) }
        return whileNoOtherProcessWrites {
            guard !records.isEmpty else { return outcome(current()) }
            guard let existing = current() else { return outcome(nil) }
            let new = Set(records.map(\.batch))
            guard let updated = write(existing + records, keeping: new, orNote: RemovalLogProblem.couldNotRecord) else {
                journal.keep(records)
                unrecorded += records
                return outcome(nil)
            }
            RemovalTotals.change(at: totals) { $0.add(records) }
            // The journal is what records these items if History is lost, so it lets them go only once History is on
            // the drive.
            if flush(url.path(percentEncoded: false)) {
                journal.forget(records.map(\.trashedItem))
            }
            // A removal that is recorded clears an earlier `.couldNotRecord`.
            if hasUnrecordedRemoval { problem = nil }
            return outcome(updated)
        }
    }

    /// Adds totals the app kept before `peel` counted too. False when they could not be written.
    public func takeIn(_ earlier: RemovalTotals) -> Bool {
        whileNoOtherProcessWrites { RemovalTotals.change(at: totals) { $0.takeIn(earlier) } }
    }

    /// How many of `urls`, moved in one removal, History can keep and still read back: at most `maximumRecords`, and
    /// fewer when their paths are long. A removal of more is refused before anything moves, since History would lose
    /// it at the next removal, or could no longer read itself.
    public static func mostAtOnce(of urls: [URL]) -> Int {
        let room = maximumBytes / 10 * 9
        var written = 0
        var count = 0
        for url in urls.prefix(maximumRecords) {
            written += estimatedRecordSize(of: url)
            guard written <= room else { break }
            count += 1
        }
        return count
    }

    /// No less than History writes for an item that was at `url`: a kilobyte for the record's own fields, and the
    /// path three times (where it was, where it went, its place on another disk), as JSON writes a URL, with every
    /// slash escaped.
    static func estimatedRecordSize(of url: URL) -> Int {
        1_024 + 3 * url.absoluteString.utf8.reduce(0) { $0 + ($1 == UInt8(ascii: "/") ? 2 : 1) }
    }

    /// Whether History at `url` can be read, known without reading it: it is not there yet, or it opens as the file
    /// it should be. A History that cannot be read is never written over, and nothing moves meanwhile.
    public static func canBeRead(at url: URL = RemovalHistory.defaultURL) -> Bool {
        readProblem(at: url) == nil
    }

    /// Why History at `url` can't be read, or nil when it can.
    public static func readProblem(at url: URL = RemovalHistory.defaultURL) -> FileProblem? {
        url.isMissing ? nil : BoundedRead.whyUnreadable(url, maximum: maximumBytes)
    }

    /// The copies of History a read set aside, whichever process did, oldest first.
    public static func setAsideCopies(of history: URL) -> [URL] {
        (DamagedFile.copies(of: history) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    public static func setAsideJournals(of history: URL) -> [URL] {
        setAsideCopies(of: RemovalJournal(beside: history).url)
    }

    /// Why a removal couldn't be recorded in History at `url` now, or nil when it could: the folder it is written
    /// into can be written, its disk has room for the copy a safe write makes of the whole file, with a megabyte to
    /// spare, and the journal beside it can take what moves meanwhile.
    public static func writeProblem(
        at url: URL = RemovalHistory.defaultURL,
        freeSpace: (URL) -> UInt64? = RemovalLog.freeSpace(at:)
    ) -> HistoryWriteProblem? {
        var folder = url.deletingLastPathComponent()
        while folder.isMissing, folder.path(percentEncoded: false) != "/" { folder = folder.deletingLastPathComponent() }
        guard access(folder.path(percentEncoded: false), W_OK) == 0 else { return .folderNotWritable(folder) }
        guard let free = freeSpace(folder) else { return .freeSpaceNotKnown(folder) }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { UInt64($0) } ?? 0
        let needed = size + 1_000_000
        guard free >= needed else { return .diskFull(free: Int64(clamping: free), needed: Int64(clamping: needed)) }
        let journal = RemovalJournal(beside: url)
        // Without its lock, a change runs alone, and two processes writing at once each lose the other's records.
        let locks = [url, journal.url].map { URL(filePath: $0.path(percentEncoded: false) + ".lock") }
        if let link = ([url, journal.url] + locks).first(where: \.isSymbolicLink) { return .aLink(link) }
        let closed = locks.first { !$0.isMissing && access($0.path(percentEncoded: false), R_OK | W_OK) != 0 }
        if let closed { return .lockClosed(closed) }
        return journal.writeProblem
    }

    /// The space free on the disk holding `folder`, as `statfs(2)` gives it.
    public static func freeSpace(at folder: URL) -> UInt64? {
        var info = statfs()
        guard statfs(folder.path(percentEncoded: false), &info) == 0 else { return nil }
        return UInt64(info.f_bavail).multipliedCapped(by: UInt64(info.f_bsize))
    }

    /// Keeps a History that cannot be read beside the new one, under another name, and starts recording again.
    public func startOver() -> StartOver {
        whileNoOtherProcessWrites {
            guard stored() == nil else { return .notNeeded }
            let answer = StartOver.settingAside(url)
            if answer == .started { problem = nil }
            return answer
        }
    }

    public func remove(_ ids: Set<UUID>) async -> RemovalLogOutcome {
        await HistorySeal.answered()
        return whileNoOtherProcessWrites {
            guard let existing = current() else { return outcome(nil) }
            let updated = existing.filter { !ids.contains($0.id) }
            return outcome(write(updated, orNote: RemovalLogProblem.couldNotUpdate))
        }
    }

    /// Reads History, first taking out the records of items back in their place, as a Put Back that was cut short
    /// leaves them: one that ended would have taken them out. Like any read, it makes nothing where there is no folder.
    public func loadForgettingWhatIsBack() async -> RemovalLogOutcome {
        await HistorySeal.answered()
        return FileLock.whileReading(beside: url) {
            guard let existing = current() else { return outcome(nil) }
            let disks = MountedDisks.now()
            let back = Set(existing.filter {
                $0.isOnAConnectedDisk(disks) && $0.located(on: disks).standing == .backInItsPlace
            }.map(\.id))
            guard !back.isEmpty else { return outcome(existing) }
            // History that couldn't be written is still read, as it was.
            let kept = write(existing.filter { !back.contains($0.id) }, orNote: RemovalLogProblem.couldNotUpdate)
            return outcome(kept ?? existing)
        }
    }

    /// What a read or change of the log answers, once it has `records` or left the file untouched (nil).
    private func outcome(_ records: [RemovalRecord]?) -> RemovalLogOutcome {
        RemovalLogOutcome(
            records: records, problem: problem, noLongerListed: RemovalTotals.read(beside: url).noLongerListed
        )
    }

    /// Runs `change` under a file lock. The app and `peel` both write this log, and the actor keeps order only
    /// inside one process.
    private func whileNoOtherProcessWrites<T>(_ change: () -> T) -> T {
        FileLock.whileHeld(beside: url, change)
    }

    /// Sets `problem`, or clears it when a read went well (nil). A good read leaves two problems in place. A
    /// damaged file stays reported, because the copy set aside is the only trace of it. `.couldNotRecord` stays
    /// until a removal is recorded: History opens by reading the older, healthy file, and that read would
    /// otherwise clear the notice before the user sees it.
    private func note(_ problem: RemovalLogProblem?) {
        if problem == nil {
            switch self.problem {
            case .damaged, .journalSetAside: return
            default: if hasUnrecordedRemoval { return }
            }
        }
        self.problem = problem
    }

    private var hasUnrecordedRemoval: Bool {
        if case .couldNotRecord = problem { true } else { false }
    }

    /// The records on disk with every removal that stopped before recording itself taken in, or nil when the file
    /// must not be replaced because it could not be read.
    private func current() -> [RemovalRecord]? {
        guard let records = stored() else { return nil }
        return takingInUnrecorded(takingInInterrupted(records))
    }

    /// Writes in what this process couldn't record before, unless the log has it already.
    private func takingInUnrecorded(_ records: [RemovalRecord]) -> [RemovalRecord] {
        guard !unrecorded.isEmpty else { return records }
        let recorded = Set(records.map { RemovalJournal.Key($0.trashedItem) })
        let missing = unrecorded.filter { !recorded.contains(RemovalJournal.Key($0.trashedItem)) }
        guard !missing.isEmpty else {
            unrecorded = []
            return records
        }
        let batches = Set(missing.map(\.batch))
        guard let written = write(records + missing, keeping: batches, orNote: RemovalLogProblem.couldNotRecord) else {
            return records
        }
        unrecorded = []
        RemovalTotals.change(at: totals) { $0.add(missing) }
        if flush(url.path(percentEncoded: false)) {
            journal.forget(missing.map(\.trashedItem))
        }
        if hasUnrecordedRemoval { problem = nil }
        return written
    }

    /// Records what the journal holds for processes that no longer run, as interrupted removals, then lets those
    /// lines go. An item History already has is not recorded again: a process may have stopped after writing
    /// History and before letting its lines go.
    private func takingInInterrupted(_ records: [RemovalRecord]) -> [RemovalRecord] {
        keepAsideAnUnreadableJournal()
        let left = journal.left()
        guard !left.lines.isEmpty else { return records }
        let recorded = Set(records.map { RemovalJournal.Key($0.trashedItem) })
        // An item a line written before its move was settled to has no time of landing to match by, so History is
        // asked for the same item in the same places.
        let places = { (item: TrashedItem) in
            [item.originalURL, item.trashedURL].map(PathPattern.comparablePath(of:))
        }
        let settled = left.settled.filter { entry in
            !records.contains {
                places($0.trashedItem) == places(entry.item) && $0.trashedItem.identity == entry.item.identity
            }
        }
        let seal = HistorySeal.current
        let interrupted = (left.written.filter { !recorded.contains(RemovalJournal.Key($0.item)) } + settled)
            .map { $0.recordToTakeIn(sealedBy: seal) }
        var updated = records
        if !interrupted.isEmpty {
            let taken = Set(interrupted.map(\.batch))
            let written = write(records + interrupted, keeping: taken, orNote: RemovalLogProblem.couldNotRecord)
            guard let written else { return records }
            updated = written
            RemovalTotals.change(at: totals) { $0.add(interrupted) }
            RefusalLog.forgetWhatTheHelperMovedLate(interrupted.map(\.trashedItem), in: RefusalLog.url(beside: url))
        }
        // Lines that came to nothing while there is no History yet have nothing to wait for on the drive.
        if interrupted.isEmpty && url.isMissing || flush(url.path(percentEncoded: false)) {
            journal.forget(left.lines)
        }
        return updated
    }

    /// The records on disk, or nil when the file must not be replaced because it could not be read.
    private func stored() -> [RemovalRecord]? {
        guard !url.isMissing else {
            note(nil)
            return []
        }
        if let kept, FileIdentity.of(url) == kept.file {
            note(nil)
            return kept.records
        }
        guard let read = BoundedRead.contents(at: url, maximum: readLimit) else {
            note(.unreadable(BoundedRead.whyUnreadable(url, maximum: readLimit)))
            return nil
        }
        let data = read.data
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = LogTime.decoding
        if let records = try? decoder.decode([RemovalRecord].self, from: data) {
            note(nil)
            kept = (read.file, records)
            return records
        }
        // A row this version cannot read (written by a later version, or broken by hand) must not cost the rest.
        let readable = (try? decoder.decode([Row].self, from: data))?.compactMap(\.record) ?? []
        guard let setAside = DamagedFile.setAside(url) else {
            note(.unreadable(nil))
            return nil
        }
        note(.damaged(setAside: setAside))
        guard !readable.isEmpty, let written = write(readable, orNote: { _ in .damaged(setAside: setAside) }) else {
            return []
        }
        return written
    }

    /// A row of the file. `record` is nil when the row does not decode.
    private struct Row: Decodable {
        let record: RemovalRecord?

        init(from decoder: any Decoder) {
            record = try? RemovalRecord(from: decoder)
        }
    }

    /// Writes `records`, less the oldest removals beyond `maximumRecords` or what is read back, never one in
    /// `protected`, counts those it left out in the totals, and answers what it wrote, or nil when it couldn't.
    private func write(
        _ records: [RemovalRecord], keeping protected: Set<UUID> = [],
        orNote failure: (FileProblem?) -> RemovalLogProblem
    ) -> [RemovalRecord]? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = LogTime.encoding
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let fitted = try Batches.fitting(
                Self.trimmed(records, keeping: protected), within: readLimit, batch: \.batch, date: \.date,
                keeping: protected, encode: { try encoder.encode($0) }
            )
            try PeelFolder.write(fitted.data, to: url)
            // Every writer takes the lock, so the file here is the one just written.
            kept = FileIdentity.of(url).map { ($0, fitted.records) }
            if fitted.records.count < records.count {
                let leftOut = Set(records.map(\.batch)).subtracting(fitted.records.map(\.batch)).count
                RemovalTotals.change(at: totals) { $0.countNoLongerListed(leftOut) }
            }
            return fitted.records
        } catch {
            // An unrecorded removal is the most serious problem, so a later failure never replaces it.
            if !hasUnrecordedRemoval { note(failure(FileProblem(error))) }
            return nil
        }
    }

    /// Sorts `records` newest first and drops the oldest batches beyond `maximumRecords`, so the file stays quick
    /// to read. A batch is dropped whole, and never one in `protected`: a removal is recorded completely or not
    /// at all, because a half-recorded one looks complete to the user.
    static func trimmed(_ records: [RemovalRecord], keeping protected: Set<UUID>) -> [RemovalRecord] {
        Batches.trimmed(records, maximum: maximumRecords, batch: \.batch, date: \.date, keeping: protected)
    }
}
