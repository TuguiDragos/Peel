import CoreServices
import Darwin
public import Foundation
import Synchronization
import UniformTypeIdentifiers
internal import PeelPrivileged

public struct FileSearchCriteria: Sendable, Hashable {
    public enum Scope: String, Sendable, Hashable, CaseIterable {
        case home
        case computer
    }

    public var name = ""
    public var kind = FileKind.any
    public var minimumSize: Int64 = 0
    public var unmodifiedDays = 0
    public var scope = Scope.home

    public init() {}

    /// True when a name, a minimum size, or a kind narrows the search. Without one, Spotlight would return every
    /// indexed file. `unmodifiedDays` alone does not count.
    public var isSearchable: Bool {
        !trimmedName.isEmpty || minimumSize > 0 || kind != .any
    }

    public var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// How many of the kind, the size and the age are chosen, each keeping out what a name alone would find.
    public var narrowingFilters: Int {
        [kind != .any, minimumSize > 0, unmodifiedDays > 0].count(where: \.self)
    }

    public func clearingFilters() -> FileSearchCriteria {
        var cleared = self
        cleared.kind = .any
        cleared.minimumSize = 0
        cleared.unmodifiedDays = 0
        return cleared
    }
}

public struct FoundFile: Sendable, Hashable, Identifiable {
    public let url: URL
    /// What moving the file would free (`ReclaimableSpace.of`).
    public let size: Int64
    /// Its length, as Finder shows it and the search's size reads it.
    public let length: Int64
    public let modificationDate: Date
    public let requiresPrivileges: Bool
    /// True when the file sits in a Library folder, so it is an app's working data rather than something the user
    /// made. Such a file is listed last and never selected for the user.
    public var belongsToAnApp = false
    /// The file's identity when it was listed. Results can stay on screen for a long time, and a file written
    /// again under the same name is not the one the row describes.
    public var identity: FileIdentity?
    /// Why Peel doesn't recommend moving it, or nil.
    public var heldBack: HoldBack?
    public var whyNobodyCanMove: HoldBack?
    /// True when File Search leaves it where it is: only an administrator could move it, or nobody can.
    public var isLeftAlone: Bool { requiresPrivileges || whyNobodyCanMove != nil }
    public var isRecommended: Bool { !isLeftAlone && !belongsToAnApp && heldBack == nil }

    public var id: URL { url }

    /// True when moving the file frees less than its length: another file shares its storage, or it takes less
    /// space than its length.
    public var freesLessThanItsLength: Bool { size < length }
}

public struct FileSearchResults: Sendable {
    public var files: [FoundFile] = []
    /// True when more than `FileSearch.maximumResults` files were found and the list was cut to that many.
    public var isTruncated = false
    /// The files Spotlight found that the list leaves out, by why. A file the cut left out counts there, not here.
    public var leftOut: [FileSearch.LeftOut: Int] = [:]
    /// The apps that keep in step the folders of files left out because they sync, each marker once.
    public var syncedBy: [SyncKeeper] = []
    /// False when the query itself could not be made or run, which is not the same as finding nothing.
    public var didRun = true
    /// The disks Spotlight doesn't index, named as Finder names them.
    public var unindexedDisks: [String] = []
    /// The disks whose index Spotlight no longer keeps up to date, as on a full disk, so what changed since may be
    /// missing.
    public var staleDisks: [String] = []
    /// True when nothing was found and Spotlight indexes none of the disks searched.
    public var isNothingIndexed = false
    /// True when Full Disk Access may be missing. Spotlight then leaves out what macOS keeps from the program that
    /// asks, such as a file in Documents, and does not say so.
    public var needsFullDiskAccess = false
}

public enum FileSearch {
    public static let maximumResults = 2_000

    public enum LeftOut: Sendable, Hashable, CaseIterable {
        /// It syncs to the person's other devices, or lives only in the cloud.
        case syncs
        case excluded
        case exclusionsNotKnown
        /// It is part of macOS, or sits inside something Peel protects.
        case protected
        case couldNotBeRead

        init(_ refusal: GuardRefusal) {
            switch refusal {
            case .inTheCloud: self = .syncs
            case .excluded: self = .excluded
            case .exclusionsNotKnown: self = .exclusionsNotKnown
            case .couldNotLookInside, .tooManyToLookThrough, .diskDidNotAnswer: self = .couldNotBeRead
            case .staysItself, .protectedLocation, .inUsrLocal, .holdsProtectedData, .holdsDocuments, .holdsALibrary,
                 .holdsWorkKeptInACache:
                self = .protected
            }
        }
    }

    enum Judgment: Equatable {
        case listed
        case leftOut(LeftOut)
        /// Not a file of the search's after all, as far as Peel can tell without downloading it.
        case skipped
    }

    /// What a Spotlight query found.
    struct Found: Sendable {
        var paths: [String] = []
        /// Those Spotlight indexed as an MPEG-2 transport stream, read only for a search for movies.
        var transportStreams: Set<String> = []
    }

    /// Runs a Spotlight query and returns what it found, or nil when it could not run, got no answer, or was stopped.
    typealias Gather = @concurrent @Sendable (sending MDQuery) async -> Found?

    /// Moves `files` to the Trash as one removal. A file written again under the same name after it was
    /// listed is a different file, so it fails with `changedSinceScan` instead, checked right before its own move.
    @concurrent
    public static func trash(_ files: [FoundFile], using trashService: TrashService) async -> TrashResult {
        let listed = Dictionary(files.map { ($0.url, $0) }) { first, _ in first }
        return await trashService.trash(files.map(\.url), refusing: { url in
            guard let identity = listed[url]?.identity,
                  FileIdentity.of(url)?.holdsTheSameContents(as: identity) == true
            else { return .changedSinceScan }
            return nil
        })
    }

    /// Returns up to `maximumResults` regular files from the Spotlight index that match `criteria` and that the
    /// removal guard allows. Files in a Library folder come after the rest, and each part is sorted largest first.
    /// Stopping the task stops the query.
    @concurrent
    public static func run(
        _ criteria: FileSearchCriteria,
        environment: SearchEnvironment = .current,
        exclusions: Exclusions = .none
    ) async -> FileSearchResults {
        let readsTypes = criteria.kind == .movies
        return await run(criteria, environment: environment, exclusions: exclusions) { query in
            await SpotlightGathering(query, readsTypes: readsTypes).found()
        }
    }

    /// The same, with the query, the disks and their index asked of `gather`, `disks` and `indexState`, so a test can
    /// stand in for them.
    static func run(
        _ criteria: FileSearchCriteria,
        environment: SearchEnvironment = .current,
        exclusions: Exclusions = .none,
        gather: Gather,
        disks: (FileSearchCriteria.Scope) -> [SpotlightIndex.Disk]? = { _ in nil },
        indexState: @escaping @Sendable (URL) async -> SpotlightIndex.State? = SpotlightIndex.recentState
    ) async -> FileSearchResults {
        guard criteria.isSearchable, let query = makeQuery(for: criteria) else {
            return FileSearchResults(didRun: false)
        }
        let scope = criteria.scope == .home ? kMDQueryScopeHome : kMDQueryScopeComputer
        MDQuerySetSearchScope(query, [scope] as CFArray, 0)
        guard let found = await gather(query), !Task.isCancelled else { return FileSearchResults(didRun: false) }
        var results = results(
            from: found.paths, transportStreams: found.transportStreams, environment: environment,
            exclusions: exclusions
        )
        guard results.didRun else { return results }
        results.needsFullDiskAccess = FullDiskAccess.mayBeMissing()
        // Files found on one disk say nothing of another, while a search of the home that found any has read its disk.
        // An index that is read-only answers with what it held, so every disk is asked about that.
        let namesUnindexed = results.files.isEmpty || criteria.scope == .computer
        let searched = disks(criteria.scope)
            ?? SpotlightIndex.disks(in: criteria.scope, home: environment.homeDirectory)
        let indexes = await searched.concurrentMap(width: searched.count) { ($0, await indexState($0.volume)) }
        for (disk, index) in indexes {
            switch index {
            case .notIndexing? where namesUnindexed: results.unindexedDisks.append(disk.name)
            case .readOnly?: results.staleDisks.append(disk.name)
            case .notIndexing?, .indexing?, nil: break
            }
        }
        guard !Task.isCancelled else { return FileSearchResults(didRun: false) }
        results.isNothingIndexed = results.files.isEmpty && !searched.isEmpty
            && results.unindexedDisks.count == searched.count
        return results
    }

    /// Turns the paths Spotlight found into results: checked on disk, sorted, cut to `maximumResults`, and what was
    /// left out counted by why. Separate from the query, so a test can pass its own paths and answers.
    static func results(
        from paths: [String],
        transportStreams: Set<String> = [],
        environment: SearchEnvironment = .current,
        exclusions: Exclusions = .none,
        refusal: ((URL) -> GuardRefusal?)? = nil,
        syncKeeper: (@Sendable (URL) -> SyncKeeper?)? = nil
    ) -> FileSearchResults {
        let syncKeeper = syncKeeper ?? SyncedFolders().keeper(of:)
        let refusal = refusal ?? RemovalGuard(
            environment: environment, exclusions: exclusions, syncKeeper: syncKeeper
        ).refusal(of:)
        let appData = AppDataFolders(home: environment.homeDirectory)
        var results = FileSearchResults()
        var candidates: [(path: String, info: stat, belongsToAnApp: Bool)] = []
        for path in paths {
            guard !Task.isCancelled else { return FileSearchResults(didRun: false) }
            var info = stat()
            guard lstat(path, &info) == 0 else {
                // A file gone since Spotlight saw it isn't left out, but one macOS kept Peel from is.
                if errno == EPERM || errno == EACCES { results.leftOut[.couldNotBeRead, default: 0] += 1 }
                continue
            }
            guard info.st_mode & S_IFMT == S_IFREG else { continue }
            candidates.append((path, info, appData.holds(path)))
        }
        // In the list's order before the guard is asked, so it is asked only about files that can make the list.
        // What an app keeps for itself goes last: the tool is for finding what the user made.
        candidates.sort {
            if $0.belongsToAnApp != $1.belongsToAnApp { return !$0.belongsToAnApp }
            return $0.info.st_size != $1.info.st_size ? $0.info.st_size > $1.info.st_size : $0.path < $1.path
        }
        var repositories: [String: Bool] = [:]
        listing: for candidate in candidates {
            guard !Task.isCancelled else { return FileSearchResults(didRun: false) }
            let url = URL(filePath: candidate.path)
            let hasRoom = results.files.count < maximumResults
            let judgment = judge(
                url, info: candidate.info, isTypedAsAStream: transportStreams.contains(candidate.path),
                refusal: refusal, syncKeeper: syncKeeper
            )
            switch judgment {
            case .skipped:
                continue
            case .leftOut(let reason):
                // Counted only while the list had room: whatever came after was left out by the cut.
                guard hasRoom else { continue }
                results.leftOut[reason, default: 0] += 1
                if reason == .syncs, let keeper = syncKeeper(url), keeper != .cloud,
                   !results.syncedBy.contains(keeper) {
                    results.syncedBy.append(keeper)
                }
            case .listed:
                guard hasRoom else {
                    results.isTruncated = true
                    break listing
                }
                let parent = ParentAccess(url.deletingLastPathComponent())
                results.files.append(FoundFile(
                    url: url,
                    size: ReclaimableSpace.of(url),
                    length: Int64(candidate.info.st_size),
                    modificationDate: Date(timeIntervalSince1970: TimeInterval(candidate.info.st_mtimespec.tv_sec)),
                    requiresPrivileges: parent.requiresPrivileges(toRemove: url),
                    belongsToAnApp: candidate.belongsToAnApp,
                    identity: FileIdentity(candidate.info),
                    heldBack: heldBack(url, environment: environment, repositories: &repositories),
                    whyNobodyCanMove: parent.whyNobodyCanMove(url)
                ))
            }
        }
        // The longest made the list, which then goes by what moving each file frees.
        results.files.sort {
            if $0.belongsToAnApp != $1.belongsToAnApp { return !$0.belongsToAnApp }
            if $0.size != $1.size { return $0.size > $1.size }
            return $0.length != $1.length
                ? $0.length > $1.length : $0.url.path(percentEncoded: false) < $1.url.path(percentEncoded: false)
        }
        return results
    }

    /// Why a listed file is held back: a wallet, a signing key, a password database, or Terraform's state may exist
    /// nowhere else, by the names a walk knows them by, a layer of models serves every model that uses it, one in
    /// /Users/Shared may be another account's, and one in a repository part of a project's work. `repositories` keeps
    /// the answer per folder, since a search lists many files of one.
    private static func heldBack(
        _ url: URL, environment: SearchEnvironment, repositories: inout [String: Bool]
    ) -> HoldBack? {
        if FileSize.isWallet(url.lastPathComponent) { return .isAWallet }
        if FileSize.isPasswordDatabase(url.lastPathComponent) { return .isAPasswordDatabase }
        if FileSize.isTerraformState(url.lastPathComponent) { return .holdsTerraformState }
        if DeveloperCaches.isALayerOfAnOllamaStore(url) { return .holdsModels }
        let shared = environment.rootDirectory.appending(path: "Users/Shared").path(percentEncoded: false)
        if PathComponents.isPath(url.path(percentEncoded: false), inside: shared) { return .sharedWithEveryone }
        let folder = url.deletingLastPathComponent()
        let key = folder.path(percentEncoded: false)
        let isInARepository = repositories[key]
            ?? DuplicateFinder.isInsideARepository(folder, home: environment.homeDirectory)
        repositories[key] = isInARepository
        return isInARepository ? .inARepository : nil
    }

    static func judge(
        _ url: URL,
        info: stat,
        isTypedAsAStream: Bool,
        refusal: (URL) -> GuardRefusal?,
        syncKeeper: (URL) -> SyncKeeper?
    ) -> Judgment {
        guard holdsItsContentsHere(info) else {
            // A transport stream is a movie only by its first bytes, and reading a file that lives only in the cloud
            // downloads it.
            return isTypedAsAStream ? .skipped : .leftOut(.syncs)
        }
        if isTypedAsAStream {
            guard let isAStream = beginsAsATransportStream(url) else { return .leftOut(.couldNotBeRead) }
            guard isAStream else { return .skipped }
        }
        // A search of this Mac finds macOS's own files by the tens of thousands, and the guard opens each it judges.
        if RemovalGuard.neverMovesAFile(at: url.path(percentEncoded: false)) { return .leftOut(.protected) }
        guard let refused = refusal(url) else { return .listed }
        // That a file syncs is what the person needs to know, whatever else the guard says: a file in iCloud Drive
        // sits in a tree the guard protects.
        if case .inTheCloud = refused { return .leftOut(.syncs) }
        return .leftOut(syncKeeper(url) != nil ? .syncs : LeftOut(refused))
    }

    /// macOS gives TypeScript's `.ts` and `.mts` the type of an MPEG-2 transport stream, a movie, so such a file is one
    /// only when it begins as one: three packets that each start with the byte 0x47, every 188 bytes (ISO/IEC 13818-1),
    /// every 192 after the 4-byte header Blu-ray adds, or every 204 with the check bytes broadcast adds to each
    /// (ETSI EN 300 744). Nil when it can't be read.
    static func beginsAsATransportStream(_ url: URL) -> Bool? {
        guard let bytes = BoundedRead.prefix(of: url, count: 409).map(Array.init) else { return nil }
        func packets(from start: Int, every length: Int) -> Bool {
            (0..<3).allSatisfy { packet in
                let place = start + packet * length
                return place < bytes.count && bytes[place] == 0x47
            }
        }
        return packets(from: 0, every: 188) || packets(from: 4, every: 192) || packets(from: 0, every: 204)
    }

    static func isATransportStream(type identifier: String) -> Bool {
        UTType(identifier)?.conforms(to: .mpeg2TransportStream) == true
    }

    /// Whether a file's contents are on this Mac. One whose contents live only in the cloud (`SF_DATALESS`) frees
    /// nothing here when moved.
    static func holdsItsContentsHere(_ info: stat) -> Bool {
        info.st_flags & UInt32(SF_DATALESS) == 0
    }

    /// The Library folder in the home folder, `/Library`, and `/System/Library`, where apps keep the data they work
    /// with. Each folder's names are read once, since a wide search asks about hundreds of thousands of paths.
    struct AppDataFolders {
        private let folders: [[String]]

        init(home: URL) {
            let library = PathPattern.comparablePath(of: home) + "/Library"
            folders = [library, "/Library", "/System/Library"].map(PathComponents.of)
        }

        /// Whether `path` sits inside one of the folders, compared name by name as `PathComponents` does.
        func holds(_ path: String) -> Bool {
            let names = PathComponents.of(path)
            return folders.contains { names.count > $0.count && names.starts(with: $0) }
        }
    }

    static func makeQuery(for criteria: FileSearchCriteria) -> MDQuery? {
        MDQueryCreate(kCFAllocatorDefault, queryString(for: criteria) as CFString, nil, nil)
    }

    static func queryString(for criteria: FileSearchCriteria) -> String {
        var clauses = [#"kMDItemContentTypeTree != "public.directory""#]
        if !criteria.trimmedName.isEmpty {
            clauses.append(nameClause(criteria.trimmedName))
        }
        if criteria.minimumSize > 0 {
            clauses.append("kMDItemFSSize >= \(criteria.minimumSize)")
        }
        if criteria.unmodifiedDays > 0 {
            clauses.append("kMDItemFSContentChangeDate < $time.today(-\(criteria.unmodifiedDays))")
        }
        if criteria.kind != .any {
            clauses.append(typeClause(for: criteria.kind))
        }
        return clauses.joined(separator: " && ")
    }

    /// Returns the Spotlight clause for file names that hold every word of `name`, in any order, as `SearchText` finds
    /// them.
    static func nameClause(_ name: String) -> String {
        SearchText.words(in: name).map { wordClause(String($0)) }.joined(separator: " && ")
    }

    /// Spotlight folds case by the Mac's primary language, and Turkish folds `I` to `ı`, so on a Mac set to Turkish,
    /// `iina` would miss IINA. So besides the word as typed, each `i`, `I`, `ı`, or `İ` is asked for as `i` and as `ı`,
    /// which between them match all four in any language. Each such letter doubles the clause, so past four, only the
    /// word as typed is asked for.
    private static func wordClause(_ word: String) -> String {
        let letters: Set<Character> = ["i", "I", "ı", "İ"]
        let count = word.filter { letters.contains($0) }.count
        guard count > 0, count <= 4 else { return "kMDItemFSName == \"*\(escaped(word))*\"cd" }
        var variants = [""]
        for character in word {
            variants = letters.contains(character)
                ? variants.flatMap { [$0 + "i", $0 + "ı"] }
                : variants.map { $0 + String(character) }
        }
        let words = [word] + variants.filter { $0 != word }
        return "(" + words.map { "kMDItemFSName == \"*\(escaped($0))*\"cd" }.joined(separator: " || ") + ")"
    }

    /// Makes user text literal inside a quoted Spotlight value.
    static func escaped(_ text: String) -> String {
        var result = ""
        for character in text {
            if "\\\"*?".contains(character) {
                result.append("\\")
            }
            result.append(character)
        }
        return result
    }

    private static func typeClause(for kind: FileKind) -> String {
        var clause = kind.includedTypes.map { "kMDItemContentTypeTree == \"\($0.identifier)\"" }.joined(separator: " || ")
        if !kind.excludedTypes.isEmpty {
            clause = "(\(clause))" + kind.excludedTypes.map { " && kMDItemContentTypeTree != \"\($0.identifier)\"" }.joined()
        }
        return "(\(clause))"
    }
}

/// One Spotlight query, stopped with the task that waits for it. The query is touched only on `queue`, where Spotlight
/// also delivers its results. The task is answered once, by whatever comes first: the finished query, its stop, or
/// `silence` with no sign from Spotlight, since on macOS 27 a query's start waits for the Spotlight server.
final class SpotlightGathering: @unchecked Sendable {
    /// One queue for every search, so a Spotlight server that never answers holds one thread, and a search waiting
    /// behind it never asks. Of user-initiated quality, for the reason `AppInspector.askingSpotlight(within:_:)` gives.
    static let queue = DispatchQueue(label: "com.tuguidragos.Peel.FileSearch", qos: .userInitiated)

    private enum Waiting {
        case notYet
        case waiting(CheckedContinuation<FileSearch.Found?, Never>)
        case answered
    }

    private let query: MDQuery
    private let readsTypes: Bool
    private let silence: Duration
    private let queue: DispatchQueue
    private let execute: @Sendable (MDQuery) -> Bool
    private let waiting = Mutex(Waiting.notYet)
    /// When Spotlight last gave a sign, in nanoseconds of uptime.
    private let lastSign = Atomic<UInt64>(0)
    // Touched only on `queue`.
    private var observers: [any NSObjectProtocol] = []
    private var isStopped = false

    init(
        _ query: MDQuery, readsTypes: Bool, silence: Duration = .seconds(15),
        queue: DispatchQueue = SpotlightGathering.queue,
        execute: @escaping @Sendable (MDQuery) -> Bool = { MDQueryExecute($0, 0) }
    ) {
        self.query = query
        self.readsTypes = readsTypes
        self.silence = silence
        self.queue = queue
        self.execute = execute
    }

    func found() async -> FileSearch.Found? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let isWaiting = waiting.withLock { state in
                    guard case .notYet = state else { return false }
                    state = .waiting(continuation)
                    return true
                }
                guard isWaiting else { return continuation.resume(returning: nil) }
                heardFromSpotlight()
                endAfterSilence(silence)
                queue.async { self.start() }
            }
        } onCancel: {
            answer(nil)
            queue.async { self.stop() }
        }
    }

    private var isAnswered: Bool {
        waiting.withLock { state in
            guard case .answered = state else { return false }
            return true
        }
    }

    /// Answers the waiting task, unless it was answered already.
    private func answer(_ found: FileSearch.Found?) {
        let waiter = waiting.withLock { state -> CheckedContinuation<FileSearch.Found?, Never>? in
            defer { state = .answered }
            guard case .waiting(let continuation) = state else { return nil }
            return continuation
        }
        waiter?.resume(returning: found)
    }

    private func heardFromSpotlight() {
        lastSign.store(DispatchTime.now().uptimeNanoseconds, ordering: .relaxed)
    }

    /// Ends the search as unanswered once Spotlight has given no sign for `silence`.
    private func endAfterSilence(_ wait: Duration) {
        let nanoseconds = Int(wait / .nanoseconds(1))
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + .nanoseconds(nanoseconds)) { [self] in
            guard !isAnswered else { return }
            let now = DispatchTime.now().uptimeNanoseconds
            let last = lastSign.load(ordering: .relaxed)
            let quiet = Duration.nanoseconds(now > last ? now - last : 0)
            guard quiet >= silence else { return endAfterSilence(silence - quiet) }
            answer(nil)
            queue.async { self.stop() }
        }
    }

    private func start() {
        // Stopped, or out of time behind another search, before it began.
        guard !isAnswered else { return }
        MDQuerySetDispatchQueue(query, queue)
        observers = [
            observe(kMDQueryProgressNotification) { [weak self] in self?.heardFromSpotlight() },
            observe(kMDQueryDidFinishNotification) { [weak self] in self?.finish() },
        ]
        let started = execute(query)
        heardFromSpotlight()
        if !started {
            answer(nil)
            stop()
        }
    }

    private func observe(_ name: CFString, _ act: @escaping @Sendable () -> Void) -> any NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: Notification.Name(name as String), object: query, queue: nil) {
            _ in act()
        }
    }

    private func finish() {
        if !isAnswered {
            answer(results())
        }
        stop()
    }

    /// Reads each result's path from the result itself, since a query's value lists never carry `kMDItemPath`.
    /// Nil once the task was answered.
    private func results() -> FileSearch.Found? {
        MDQueryDisableUpdates(query)
        var found = FileSearch.Found()
        for index in 0..<MDQueryGetResultCount(query) {
            if index.isMultiple(of: 256) {
                guard !isAnswered else { return nil }
                heardFromSpotlight()
            }
            guard let pointer = MDQueryGetResultAtIndex(query, index) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(pointer).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String else { continue }
            found.paths.append(path)
            if readsTypes, let type = MDItemCopyAttribute(item, kMDItemContentType) as? String,
               FileSearch.isATransportStream(type: type) {
                found.transportStreams.insert(path)
            }
        }
        return found
    }

    /// Stops the query, once, and lets go of its notifications.
    private func stop() {
        guard !isStopped else { return }
        isStopped = true
        MDQueryStop(query)
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }
}
