public import Foundation
internal import PeelPrivileged

/// One command of Homebrew that Peel ran and that deletes for good: an uninstall, or a cleanup.
public struct HomebrewDeletion: Sendable, Codable, Hashable, Identifiable {
    public enum Command: String, Sendable {
        case uninstall
        case cleanup
        case olderDownloads
        case everyDownload
    }

    public let id: UUID
    public let date: Date
    /// `Command.rawValue`: a word, so later versions can still read it.
    public let command: String
    /// The package an uninstall named, or nil for a cleanup.
    public let package: String?
    /// Whether Homebrew ended without an error. A command that failed may still have deleted part of what it named.
    public let finished: Bool
    /// What Homebrew said, its end kept when it said more than `HomebrewDeletionLog.maximumOutput`.
    public let output: String
}

/// The list History shows of what Homebrew deleted when Peel ran it, which nothing can put back. Nothing reads it to
/// decide anything: a write that fails costs only the entry, and a file that cannot be read is never written over.
public actor HomebrewDeletionLog {
    public enum Problem: Sendable, Equatable {
        /// The file could not be decoded. It was set aside under this name, and the rows that could be read were kept.
        case damaged(setAside: URL)
        /// The file could not be read or set aside, so nothing is written to it.
        case unreadable(FileProblem?)
        case couldNotRecord(FileProblem?)
    }

    public static let maximumOutput = 64 * 1_024
    static let maximumBytes = 16 * 1_024 * 1_024

    public nonisolated let url: URL
    private let maximumRecords: Int
    /// What a read takes at most, which every write keeps the file within.
    private let readLimit: Int
    private var kept: (file: FileIdentity, records: [HomebrewDeletion])?
    private var problem: Problem?

    public init(url: URL = RemovalHistory.homebrewDeletionsURL) {
        self.init(url: url, maximumRecords: 1_000, readLimit: Self.maximumBytes)
    }

    init(url: URL, maximumRecords: Int, readLimit: Int = maximumBytes) {
        self.url = url
        self.maximumRecords = maximumRecords
        self.readLimit = readLimit
    }

    public static func url(beside history: URL) -> URL {
        history.deletingLastPathComponent().appending(path: RemovalHistory.homebrewDeletionsURL.lastPathComponent)
    }

    /// The commands written down, newest first. Nil records when the file could not be read.
    public func load() async -> (records: [HomebrewDeletion]?, problem: Problem?) {
        FileLock.whileReading(beside: url) { (current(), problem) }
    }

    /// Writes down one command, and says what kept it from being written. Past the cap, the oldest go.
    @discardableResult
    public func add(
        _ command: HomebrewDeletion.Command, package: String?, finished: Bool, output: String, date: Date = .now
    ) async -> Problem? {
        let record = HomebrewDeletion(
            id: UUID(), date: date, command: command.rawValue, package: package, finished: finished,
            output: Self.end(of: output)
        )
        return FileLock.whileHeld(beside: url) {
            guard let existing = current() else { return problem }
            if let failure = write(Array(([record] + existing).prefix(maximumRecords)), keeping: [record.id]) {
                problem = .couldNotRecord(failure)
            } else if hasUnrecordedCommand {
                problem = nil
            }
            return problem
        }
    }

    private var hasUnrecordedCommand: Bool {
        if case .couldNotRecord = problem { true } else { false }
    }

    /// Sets `problem`, or clears it after a good read (nil), as `RefusalLog` does: a damaged file stays reported while
    /// the copy set aside is there, and `.couldNotRecord` until a command is written down.
    private func note(_ problem: Problem?) {
        if problem == nil {
            if case .damaged(let setAside) = self.problem, !setAside.isMissing { return }
            if hasUnrecordedCommand { return }
        }
        self.problem = problem
    }

    /// Forgets the entries `ids` name, as History's Forget asks. False when the file could not be read or written, so
    /// they are still listed.
    public func forget(_ ids: Set<UUID>) async -> Bool {
        FileLock.whileHeld(beside: url) {
            guard let existing = current() else { return false }
            let kept = existing.filter { !ids.contains($0.id) }
            guard kept.count < existing.count else { return true }
            return write(kept) == nil
        }
    }

    /// Keeps a file that cannot be read beside a new one, under another name, and starts writing entries down again.
    public func startOver() async -> StartOver {
        FileLock.whileHeld(beside: url) {
            guard current() == nil else { return .notNeeded }
            let answer = StartOver.settingAside(url)
            if answer == .started { problem = nil }
            return answer
        }
    }

    /// The last `maximumOutput` bytes of `output`, cut at the start of a line where one begins within them.
    static func end(of output: String) -> String {
        let bytes = Array(output.utf8)
        guard bytes.count > maximumOutput else { return output }
        let tail = bytes.suffix(maximumOutput)
        let start = tail.firstIndex(of: UInt8(ascii: "\n")).map { $0 + 1 } ?? tail.startIndex
        return String(decoding: tail[start...], as: UTF8.self)
    }

    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = LogTime.decoding
        return decoder
    }

    /// The records in the file. A file that fails to decode is set aside and its readable rows kept. Nil when the file
    /// could not be read or set aside, so it must not be written over.
    private func current() -> [HomebrewDeletion]? {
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
        if let records = (try? Self.decoder().decode([HomebrewDeletion].self, from: read.data)).map(Self.eachOnce) {
            note(nil)
            kept = (read.file, records)
            return records
        }
        // A row that a later version wrote, or that a hand edit broke, must not cost the other rows.
        let readable = Self.eachOnce(
            (try? Self.decoder().decode([Row].self, from: read.data))?.compactMap(\.record) ?? []
        )
        guard let setAside = DamagedFile.setAside(url) else {
            note(.unreadable(nil))
            return nil
        }
        note(.damaged(setAside: setAside))
        if !readable.isEmpty { write(readable) }
        return readable
    }

    /// `records` with one of each identifier, by which a list tells its rows apart: any process can rewrite the file.
    private static func eachOnce(_ records: [HomebrewDeletion]) -> [HomebrewDeletion] {
        var seen: Set<UUID> = []
        return records.filter { seen.insert($0.id).inserted }
    }

    /// One row of the file, dropped when a field is missing or malformed: any process can rewrite the file.
    private struct Row: Decodable {
        let record: HomebrewDeletion?

        init(from decoder: any Decoder) {
            record = try? HomebrewDeletion(from: decoder)
        }
    }

    /// Writes `records`, less the oldest that would not fit in what a read takes, never one in `protected`.
    @discardableResult
    private func write(_ records: [HomebrewDeletion], keeping protected: Set<UUID> = []) -> FileProblem? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = LogTime.encoding
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let fitted = try Batches.fitting(
                records, within: readLimit, batch: \.id, date: \.date, keeping: protected,
                encode: { try encoder.encode($0) }
            )
            try PeelFolder.write(fitted.data, to: url)
            kept = FileIdentity.of(url).map { ($0, fitted.records) }
            return nil
        } catch {
            return FileProblem(error)
        }
    }
}
