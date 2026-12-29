public import Foundation
internal import PeelPrivileged

public struct RefusalRecord: Sendable, Codable, Hashable, Identifiable {
    public let id: UUID
    /// What one removal refused shares a batch, so History shows it as one entry. A record without one is an entry
    /// of its own.
    public let batch: UUID?
    public let url: URL
    /// `TrashFailure.Reason.name`: a word, not the sentence shown on screen, so later versions can still read it.
    public let reason: String
    public let detail: String?
    public let error: SystemError?
    public let date: Date
    public let source: String
    /// A key for a source Peel names itself, as in `RemovalRecord.sourceKey`.
    public let sourceKey: String?
    public let tool: String

    public init(
        failure: TrashFailure,
        date: Date = .now,
        source: String,
        sourceKey: String? = nil,
        tool: String,
        batch: UUID? = nil
    ) {
        id = UUID()
        self.batch = batch
        url = failure.url
        reason = failure.reason.name
        detail = failure.reason.detail
        error = failure.error
        self.date = date
        self.source = source
        self.sourceKey = sourceKey
        self.tool = tool
    }
}

extension RefusalRecord {
    /// Why the item stayed, with what macOS reported worded in the reader's language (`SystemError`), or nil for a
    /// word this version doesn't know.
    public var failureReason: TrashFailure.Reason? {
        if reason == "failed", let error { return .failed(error.description(of: url)) }
        return TrashFailure.Reason(name: reason, detail: detail)
    }
}

/// What went wrong reading or writing the refusal log, for History to say.
public enum RefusalLogProblem: Sendable, Equatable {
    /// The file could not be decoded. It was set aside under this name, and the rows that could be read were kept.
    case damaged(setAside: URL)
    /// The file could not be read or set aside, so nothing is written to it: it is the only copy of what was
    /// refused. And why, when Peel knows.
    case unreadable(FileProblem?)
    /// What the last removal refused could not be written down.
    case couldNotRecord(FileProblem?)
}

/// A record of what Peel was asked to move and refused, so the decisions can be read back. Only refusals of
/// items the user asked to move go in, never what a scan held back. Access goes through an actor and an
/// advisory lock on the file, as in `RemovalLog`, because the `peel` tool writes here too.
public actor RefusalLog {
    public static let maximumRecords = 5_000
    static let maximumBytes = 16 * 1_024 * 1_024

    public nonisolated let url: URL
    /// What was last read or written, kept while the file stays the same, as in `RemovalLog`.
    private var kept: (file: FileIdentity, records: [RefusalRecord])?
    private var problem: RefusalLogProblem?
    private let readLimit: Int
    /// A clear holds the file's lock while its files move, so every other call waits for it here: asking for the lock
    /// this process already holds would stop this actor, and the clear with it.
    private var clearing: Task<Bool, Never>?

    public init(url: URL = RemovalHistory.refusalsURL) {
        self.init(url: url, readLimit: Self.maximumBytes)
    }

    init(url: URL, readLimit: Int) {
        self.url = url
        self.readLimit = readLimit
    }

    /// The refusal log kept beside History at `history`.
    static func url(beside history: URL) -> URL {
        history.deletingLastPathComponent().appending(path: RemovalHistory.refusalsURL.lastPathComponent)
    }

    /// Forgets the refusals written after the helper went silent that said it might still move one of `moved`, which
    /// History took in from the journal: the helper moved it after Peel stopped waiting. A file that can't be read
    /// is left as it is.
    static func forgetWhatTheHelperMovedLate(_ moved: [TrashedItem], in url: URL) {
        let movedAt = Dictionary(
            moved.map { (PathPattern.comparablePath(of: $0.originalURL), $0.date) }, uniquingKeysWith: min
        )
        FileLock.whileHeld(beside: url) {
            guard let read = BoundedRead.contents(at: url, maximum: maximumBytes),
                  let records = try? decoder().decode([RefusalRecord].self, from: read.data) else { return }
            let kept = records.filter { record in
                guard record.reason == "failed", record.detail.flatMap(FixedSentence.init) == .helperMayStillMove,
                      let date = movedAt[PathPattern.comparablePath(of: record.url)] else { return true }
                return record.date < date
            }
            guard kept.count < records.count, let data = try? encoder().encode(kept) else { return }
            try? PeelFolder.write(data, to: url)
        }
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = LogTime.decoding
        return decoder
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = LogTime.encoding
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    /// The records, with what is still to be said about the file (`note`). Nil records when the file could not be
    /// read: what was refused is then not known, which is not the same as nothing refused.
    public func load() async -> (records: [RefusalRecord]?, problem: RefusalLogProblem?, noLongerListed: Int) {
        await afterAnyClear()
        return loaded()
    }

    /// What `load()` answers once no clear is running.
    func loaded() -> (records: [RefusalRecord]?, problem: RefusalLogProblem?, noLongerListed: Int) {
        FileLock.whileReading(beside: url) {
            let records = current()
            return (records, problem, RemovalTotals.read(beside: url).refusalsNoLongerListed)
        }
    }

    /// Writes down what one removal refused, and says what kept it from being written. The parts of one pass
    /// through several tools share its `batch`, so History shows them as one entry. Past the cap, the oldest
    /// removals are dropped whole.
    @discardableResult
    public func add(
        _ failures: [TrashFailure], source: String, sourceKey: String? = nil, tool: String, batch: UUID = UUID(),
        date: Date = .now
    ) async -> RefusalLogProblem? {
        await afterAnyClear()
        let records = failures.map {
            RefusalRecord(failure: $0, date: date, source: source, sourceKey: sourceKey, tool: tool, batch: batch)
        }
        guard !records.isEmpty else { return nil }
        return FileLock.whileHeld(beside: url) {
            guard let existing = current() else { return problem }
            let every = existing + records
            let trimmed = Batches.trimmed(
                every, maximum: Self.maximumRecords, batch: { $0.batch ?? $0.id }, date: \.date, keeping: [batch]
            )
            if let failure = write(trimmed, keeping: [batch]) {
                note(.couldNotRecord(failure))
                return problem
            }
            let listed = Set((kept?.records ?? trimmed).map { $0.batch ?? $0.id })
            let leftOut = Set(every.map { $0.batch ?? $0.id }).subtracting(listed).count
            if leftOut > 0 {
                RemovalTotals.change(at: RemovalTotals.url(beside: url)) { $0.countRefusalsNoLongerListed(leftOut) }
            }
            if hasUnrecordedRefusal { problem = nil }
            return problem
        }
    }

    /// Forgets the removals `batches` name, each whole, as History's Forget asks. False when the file could not be read
    /// or written, so they are still listed.
    public func forget(batches: Set<UUID>) async -> Bool {
        await afterAnyClear()
        return FileLock.whileHeld(beside: url) {
            guard let existing = current() else { return false }
            let kept = existing.filter { !batches.contains($0.batch ?? $0.id) }
            guard kept.count < existing.count else { return true }
            return write(kept) == nil
        }
    }

    /// Keeps a file that cannot be read beside a new one, under another name, and starts writing refusals down again.
    public func startOver() async -> StartOver {
        await afterAnyClear()
        return FileLock.whileHeld(beside: url) {
            guard current() == nil else { return .notNeeded }
            let answer = StartOver.settingAside(url)
            if answer == .started { problem = nil }
            return answer
        }
    }

    /// Whether nothing is left to forget: no refusal written down, no file that can't be read, and no copy set aside.
    public func holdsNothing() async -> Bool {
        await afterAnyClear()
        return FileLock.whileReading(beside: url) { current() == [] && copies == [] }
    }

    private var copies: [URL]? { DamagedFile.copies(of: url)?.filter(Self.isAFile) }

    private static func isAFile(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path(percentEncoded: false), &info) == 0 && info.st_mode & S_IFMT == S_IFREG
    }

    /// Moves the file and the copies set aside to the Trash, so every refusal is forgotten and can still be taken back
    /// from there. Only files move, never a folder or a link put in their place, and a refusal written meanwhile waits.
    public func clear(through service: TrashService) async -> Bool {
        await afterAnyClear()
        let clearing = Task {
            defer { self.clearing = nil }
            return await movingToTheTrash(through: service)
        }
        self.clearing = clearing
        return await clearing.value
    }

    private func afterAnyClear() async {
        while let clearing { _ = await clearing.value }
    }

    private func movingToTheTrash(through service: TrashService) async -> Bool {
        await FileLock.whileHeld(beside: url, waitingFor: {
            guard var files = copies else { return false }
            if !url.isMissing {
                guard Self.isAFile(url) else { return false }
                files.insert(url, at: 0)
            }
            guard !files.isEmpty else { return true }
            guard await service.trashOwnFiles(files).failures.isEmpty else { return false }
            problem = nil
            return true
        })
    }

    /// The records in the file. A file that fails to decode is set aside and its readable rows kept. Nil when the
    /// file could not be read or set aside, so it must not be written over.
    private func current() -> [RefusalRecord]? {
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
        let decoder = Self.decoder()
        if let records = try? decoder.decode([RefusalRecord].self, from: data) {
            note(nil)
            kept = (read.file, records)
            return records
        }
        // A row that a later version wrote, or that a hand edit broke, must not cost the other rows.
        let readable = (try? decoder.decode([Row].self, from: data))?.compactMap(\.record) ?? []
        guard let setAside = DamagedFile.setAside(url) else {
            note(.unreadable(nil))
            return nil
        }
        note(.damaged(setAside: setAside))
        if !readable.isEmpty {
            write(readable)
        }
        return readable
    }

    /// Sets `problem`, or clears it after a good read (nil), as `RemovalLog` does: a damaged file stays reported while
    /// the copy set aside is there, since it is the only trace of it, and `.couldNotRecord` until a refusal is written.
    private func note(_ problem: RefusalLogProblem?) {
        if problem == nil {
            if case .damaged(let setAside) = self.problem, !setAside.isMissing { return }
            if hasUnrecordedRefusal { return }
        }
        self.problem = problem
    }

    /// One row of the file. A row with a missing or malformed field is dropped and the others are kept: any
    /// process can rewrite the file.
    private struct Row: Decodable {
        let record: RefusalRecord?

        init(from decoder: any Decoder) {
            record = try? RefusalRecord(from: decoder)
        }
    }

    private var hasUnrecordedRefusal: Bool {
        if case .couldNotRecord = problem { true } else { false }
    }

    /// Writes `records`, less the oldest removals that wouldn't fit in what is read back, never one in `protected`,
    /// and answers why it couldn't, or nil once it did.
    @discardableResult
    private func write(_ records: [RefusalRecord], keeping protected: Set<UUID> = []) -> FileProblem? {
        let encoder = Self.encoder()
        do {
            let fitted = try Batches.fitting(
                records, within: readLimit, batch: { $0.batch ?? $0.id }, date: \.date, keeping: protected,
                encode: { try encoder.encode($0) }
            )
            try PeelFolder.write(fitted.data, to: url)
            // Every writer takes the lock, so the file here is the one just written.
            kept = FileIdentity.of(url).map { ($0, fitted.records) }
            return nil
        } catch {
            return FileProblem(error)
        }
    }
}
