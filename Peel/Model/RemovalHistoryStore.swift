import Accessibility
import Foundation
import Observation
import PeelCore

nonisolated struct RemovalBatch: Identifiable, Hashable {
    let id: UUID
    /// Every tool the batch moved from, in the order they moved: one, or several for a batch that moved what was
    /// selected in more than one tool.
    let tools: [Tool]
    let date: Date
    let records: [RemovalRecord]
    /// The title the row shows: the parts' titles in the order they moved, or the first few and how many more
    /// pages there are.
    let title: String
    /// Every part's title, which a search looks through. A source Peel stored with a key is shown in the user's
    /// language, any other source as stored.
    let partTitles: [String]

    init(id: UUID, parts: [RemovalPart], date: Date, records: [RemovalRecord]) {
        self.id = id
        tools = Self.tools(of: parts)
        self.date = date
        self.records = records
        partTitles = Self.titles(of: parts)
        title = Self.title(naming: partTitles)
    }

    /// The one tool the batch moved from, or nil for a batch from several.
    var tool: Tool? { tools.count == 1 ? tools[0] : nil }

    static func tools(of parts: [RemovalPart]) -> [Tool] {
        var tools: [Tool] = []
        for tool in parts.compactMap({ Tool(rawValue: $0.tool) }) where !tools.contains(tool) {
            tools.append(tool)
        }
        return tools
    }

    static func titles(of parts: [RemovalPart]) -> [String] {
        parts.map { title(source: $0.source, key: $0.sourceKey, tool: Tool(rawValue: $0.tool)) }
    }

    static func title(naming titles: [String]) -> String {
        RemovalPart.name(titles, more: { String(inflecting: "^[\($0) more page](inflect: true)") }) {
            $0.formatted(.list(type: .and))
        }
    }

    static func title(source: String, key: String?, tool: Tool?) -> String {
        guard let key else { return source }
        if key == "tool", let tool { return String(localized: tool.title) }
        // What a removal moved before Peel quit or stopped, taken into History the next time it was read.
        if key == "interrupted" { return String(localized: "Interrupted Removal") }
        if key.hasPrefix("space."), let words = SpaceItem.words(for: String(key.dropFirst("space.".count))) {
            return String(localized: words.title)
        }
        if key.hasPrefix("installers."), let kind = InstallerItem.Kind(rawValue: String(key.dropFirst("installers.".count))) {
            return String(localized: kind.title)
        }
        if key.hasPrefix("apps."), let count = Int(key.dropFirst("apps.".count)) {
            return String(inflecting: "^[\(count) app](inflect: true)")
        }
        if key.hasPrefix("casks."), let count = Int(key.dropFirst("casks.".count)) {
            return String(inflecting: "^[\(count) cask](inflect: true)")
        }
        if key.hasPrefix("receipts."), let count = Int(key.dropFirst("receipts.".count)) {
            return String(inflecting: "^[\(count) receipt](inflect: true)")
        }
        if key.hasPrefix("reset.") {
            return String(localized: "Reset of \(String(key.dropFirst("reset.".count)))")
        }
        if key.hasPrefix("savedSettings.") {
            return String(localized: "Settings Saved for \(String(key.dropFirst("savedSettings.".count)))")
        }
        return source
    }

    /// What Edit > Undo says for a removal of `parts` titled `title` that moved `records`: a reset by its app, an
    /// uninstall by its apps, and anything else as Finder names a move, since a page's title is no thing that went.
    static func undoTitle(of parts: [RemovalPart], title: String, records: [RemovalRecord]) -> String {
        if parts.count == 1, let key = parts[0].sourceKey, key.hasPrefix("reset.") {
            return String(localized: "Undo Reset \(String(key.dropFirst("reset.".count)))")
        }
        let movedAnApp = records.contains { $0.originalURL.isNamedAsAnApp }
        if movedAnApp, parts.allSatisfy({ $0.tool == Tool.applications.rawValue }) {
            return String(localized: "Undo Remove \(title)")
        }
        if records.count == 1, let record = records.first {
            return String(localized: "Undo Move of “\(record.originalURL.lastPathComponent)”")
        }
        return String(inflecting: "Undo Move of ^[\(records.count) Item](inflect: true)")
    }

    var size: SizeTotal { records.totalSize }

    @MainActor
    var movedAnnouncement: AttributedString {
        size.isComplete && size.known > 0
            ? AttributedString(localized: "Moved ^[\(records.count) item](inflect: true) to the Trash, \(size.known.byteCount).")
            : AttributedString(localized: "Moved ^[\(records.count) item](inflect: true) to the Trash.")
    }
}

/// A removal written into History part by part, so what each part moved is there as soon as it moved, and told
/// once, by `RemovalHistoryStore.finish`.
struct RemovalInProgress {
    let batch = UUID()
    /// What the removal refused is an entry of its own, and History's list tells its entries apart by id, so it
    /// never shares the removal's.
    let refusals = UUID()
    fileprivate(set) var records: [RemovalRecord] = []
}

/// What Peel was asked to move in one removal and did not.
nonisolated struct RefusalBatch: Identifiable, Hashable {
    let id: UUID
    let date: Date
    let records: [RefusalRecord]
    /// The sources in the user's language, named as `RemovalBatch` names them.
    let title: String
    let partTitles: [String]

    init(_ group: RefusalGroup) {
        id = group.id
        date = group.date
        records = group.records
        partTitles = RemovalBatch.titles(of: group.parts)
        title = RemovalBatch.title(naming: partTitles)
    }
}

@Observable
final class RemovalHistoryStore {
    private let log: RemovalLog
    private let refusals: RefusalLog
    private let deletions: HomebrewDeletionLog
    /// Where a removal History couldn't record is told, with whatever else the removal left to tell, and what an
    /// Undo left in the Trash.
    private let outcome: RemovalOutcome?
    private let knowsTheExclusions: () -> Bool
    private let removesPeel: () -> Bool
    private let restoring: ([TrashedItem], Bool, UncheckedItems) async -> TrashService.Restored
    private let reading: @Sendable (RemovalLog) async -> RemovalLogOutcome
    private let announcing: (AttributedString) -> Void
    /// Read again here once History has counted a removal, rather than by each tool.
    var stats: LifetimeStats?
    /// The last batch moved, for Undo. `@Environment(\.undoManager)` is nil in an app with no documents,
    /// so the Edit menu's own item is replaced by one that asks this (`PeelCommands`).
    private(set) var undoable: (records: [RemovalRecord], title: String)?
    /// The last batch moved in this session, which the removal bar briefly reports.
    private(set) var justMoved: RemovalBatch?
    /// What that batch took without a question, so nothing named it to the person.
    private var unasked: Unasked?
    /// Whether the helper can act. The window keeps this current, so Undo in the Edit menu can use the helper.
    var canUseHelper = false
    private(set) var records: [RemovalRecord] = []
    /// The records grouped into batches. Worked out once when the records change, because the list reads this
    /// several times per render.
    private(set) var batches: [RemovalBatch] = []
    /// Whether the log and the refusals have been read at all, so an empty list is not taken for an empty History.
    private(set) var hasLoaded = false
    /// The wait for that first reading.
    let wait = LongWait()
    /// What a search looks through, built once with the batches rather than walked on every keystroke.
    private(set) var searchKeys: [RemovalBatch.ID: String] = [:]
    /// What Peel was asked to move and did not, one removal to an entry, newest first.
    private(set) var refusalBatches: [RefusalBatch] = []
    private(set) var refusalSearchKeys: [RefusalBatch.ID: String] = [:]
    /// What Homebrew deleted when Peel ran it, newest first, which nothing can put back.
    private(set) var homebrewDeletions: [HomebrewDeletion] = []
    private(set) var homebrewSearchKeys: [HomebrewDeletion.ID: String] = [:]
    private(set) var homebrewDeletionProblem: HomebrewDeletionLog.Problem?
    /// Moves only when the removals or refusals listed change, so a search over the earlier lists is made again.
    private(set) var revision = 0
    /// What the last read or change of the refusal log met, which the Not Moved list says.
    private(set) var refusalProblem: RefusalLogProblem?
    private(set) var problem: RemovalLogProblem?
    /// How many older removals History no longer lists, having left them out past its limits.
    private(set) var noLongerListed = 0
    private(set) var refusalsNoLongerListed = 0
    private var toldRefusalsNoLongerListed: Int?
    /// The count History's page said last, read from the preferences once History has left something out.
    private var toldNoLongerListed: Int?
    /// Why History cannot be read, which holds every removal back, as the Trash service does; nil while it can. Known
    /// without reading it: at launch, when Peel comes forward, and with every read or change of History.
    private(set) var readProblem: FileProblem?
    /// Why History cannot be written, as on a full disk, which holds every removal back too. Known the same way.
    private(set) var writeProblem: HistoryWriteProblem?
    /// The copies of History and of its journal a read set aside, by this process or another, while they are there.
    private(set) var setAsideCopies: [URL] = []
    private(set) var setAsideJournals: [URL] = []
    private(set) var isRestoring = false
    var selection: RemovalBatch.ID?
    /// By record, not by path: Space and Developer move the same cache folders again and again, so one path
    /// sits in many batches.
    var selectedIDs: Set<RemovalRecord.ID> = []
    /// The removals and the Not Moved entries checked in History's list, for its Forget.
    var checkedRemovals: Set<RemovalBatch.ID> = []
    var checkedRefusals: Set<RefusalBatch.ID> = []
    var checkedHomebrewDeletions: Set<HomebrewDeletion.ID> = []
    var failures: [RemovalRecord.ID: RestoreFailure] = [:]
    /// Counts the times a removal's page has to look in the Trash again: History read again, by Reload or as Peel came
    /// forward, and a Put Back that brought something back, whatever History could write of it.
    private(set) var trashLooks = 0
    /// Counts the Put Backs that brought something back, which any page may list wherever it moved from, so each lists
    /// again: a plug-in an uninstall moved comes back to Plug-ins' list too.
    private(set) var putBacks = 0
    /// The count each page last listed under, kept here so a page off screen at a Put Back lists it when it returns.
    @ObservationIgnored private var listedAfterPutBack = ScannedRevisions()
    @ObservationIgnored private var listedRefusals: [RefusalRecord] = []
    /// Counts each change of what History lists. The lists are prepared off the main actor, and one prepared for an
    /// older change must never replace a newer one.
    private var listedChange = 0
    private var refusalChange = 0
    private var deletionChange = 0
    @ObservationIgnored private let defaults: UserDefaults

    func batch(_ id: RemovalBatch.ID?) -> RemovalBatch? {
        batches.first { $0.id == id }
    }

    func refusals(_ id: RefusalBatch.ID?) -> RefusalBatch? {
        refusalBatches.first { $0.id == id }
    }

    func homebrewDeletion(_ id: HomebrewDeletion.ID?) -> HomebrewDeletion? {
        homebrewDeletions.first { $0.id == id }
    }

    /// `restoring` puts items back, for each the reason it stayed or nil, and `knowsTheExclusions` says whether
    /// anything may move: both are the app's own unless a test stands in for them. Without `deletions`, the list of
    /// what Homebrew deleted is the one beside `log`.
    init(
        log: RemovalLog = RemovalLog(),
        refusals: RefusalLog = RefusalLog(),
        deletions: HomebrewDeletionLog? = nil,
        outcome: RemovalOutcome? = nil,
        knowsTheExclusions: @escaping () -> Bool = { ExclusionsStore.shared.exclusions.isKnown },
        removesPeel: @escaping () -> Bool = { false },
        restoring: @escaping ([TrashedItem], Bool, UncheckedItems) async -> TrashService.Restored = {
            await TrashService(exclusions: ExclusionsStore.shared.exclusions)
                .restore($0, canUseHelper: $1, unchecked: $2)
        },
        reading: @escaping @Sendable (RemovalLog) async -> RemovalLogOutcome = { await $0.loadForgettingWhatIsBack() },
        announcing: @escaping (AttributedString) -> Void = { AccessibilityNotification.Announcement($0).post() },
        defaults: UserDefaults = PeelPreferences.store
    ) {
        self.log = log
        self.reading = reading
        self.defaults = defaults
        self.refusals = refusals
        self.deletions = deletions ?? HomebrewDeletionLog(url: HomebrewDeletionLog.url(beside: log.url))
        self.outcome = outcome
        self.knowsTheExclusions = knowsTheExclusions
        self.removesPeel = removesPeel
        self.restoring = restoring
        self.announcing = announcing
    }

    func load() async {
        await apply(await reading(log))
        await loadRefusals()
        await loadHomebrewDeletions()
        hasLoaded = true
    }

    /// Shows History as a page opened anew would: read again, without the reasons the last Put Back gave, and with
    /// the Trash looked at again.
    func reload() async {
        failures = [:]
        await readAgain()
    }

    /// Reads History again as Peel comes forward, since `peel` may have moved or put back something meanwhile, once
    /// History is in use: its page was opened, or Undo can put back a removal of this session.
    func readAgainIfInUse() async {
        guard hasLoaded || undoable != nil else { return }
        await readAgain()
    }

    /// Reads History before a removal's page looks in the Trash, so the page never looks with records `peel` changed.
    private func readAgain() async {
        let listed = Set(records.map(\.id))
        await load()
        // What left History meanwhile, `peel restore` may have put back.
        if !listed.isSubset(of: records.map(\.id)) { putBacks += 1 }
        trashLooks += 1
        // The Trash may have been emptied since.
        if movedUnasked != nil, let moved = justMoved,
           await !RemovalStanding.stillGone(moved.records).isEmpty, moved.id == justMoved?.id {
            unasked = nil
        }
    }

    /// Whether History was read and lists nothing. One that can't be read now isn't known to be empty.
    var isKnownEmpty: Bool {
        guard hasLoaded, batches.isEmpty, refusalBatches.isEmpty, homebrewDeletions.isEmpty else { return false }
        if case .unreadable = shownProblem { return false }
        return true
    }

    var isUnreadable: Bool { readProblem != nil }

    /// The problem History's page shows: that History cannot be read, as soon as that is known, otherwise what the
    /// last read or change of it met.
    var shownProblem: RemovalLogProblem? {
        readProblem.map { .unreadable($0) } ?? problem
    }

    /// How many older removals History no longer lists, while its page has not said that count yet.
    var untoldNoLongerListed: Int? {
        noLongerListed > 0 && noLongerListed != toldNoLongerListed ? noLongerListed : nil
    }

    /// How many older removals Not Moved no longer lists, while History's page has not said that count yet.
    var untoldRefusalsNoLongerListed: Int? {
        refusalsNoLongerListed > 0 && refusalsNoLongerListed != toldRefusalsNoLongerListed
            ? refusalsNoLongerListed : nil
    }

    func tellRefusalsNoLongerListed(_ count: Int) {
        guard toldRefusalsNoLongerListed != count else { return }
        toldRefusalsNoLongerListed = count
        defaults.set(count, forKey: SettingsKey.toldRefusalsNoLongerListed)
    }

    /// Notes that History's page said it no longer lists `count` older removals, so it says each count once.
    func tellNoLongerListed(_ count: Int) {
        guard toldNoLongerListed != count else { return }
        toldNoLongerListed = count
        defaults.set(count, forKey: SettingsKey.toldNoLongerListed)
    }

    /// Looks again at whether History can be read and written, which costs no read of it. A journal that can't be read
    /// is kept aside first, as a read of History keeps it, so it holds nothing back.
    func checkReadability() async {
        let problem = await log.setAsideAnUnreadableJournal()
        if self.problem != problem { self.problem = problem }
        let readProblem = RemovalLog.readProblem(at: log.url)
        let writeProblem = readProblem == nil ? RemovalLog.writeProblem(at: log.url) : nil
        if self.readProblem != readProblem { self.readProblem = readProblem }
        if self.writeProblem != writeProblem { self.writeProblem = writeProblem }
        let copies = RemovalLog.setAsideCopies(of: log.url)
        if setAsideCopies != copies { setAsideCopies = copies }
        let journals = RemovalLog.setAsideJournals(of: log.url)
        if setAsideJournals != journals { setAsideJournals = journals }
    }

    /// The copies set aside that the page doesn't name already, as the problem of a read that just made one.
    var untoldSetAsideCopies: [URL] {
        guard case .damaged(let named) = shownProblem else { return setAsideCopies }
        return setAsideCopies.filter { $0 != named }
    }

    /// The same of its journal, said once: the notice of one set aside just now holds for those before it.
    var untoldSetAsideJournals: [URL] {
        if case .journalSetAside = shownProblem { [] } else { setAsideJournals }
    }

    /// Keeps a History that cannot be read beside a new one, and records again.
    @discardableResult
    func startOver() async -> StartOver {
        let answer = await log.startOver()
        await apply(await log.load())
        return answer
    }

    @discardableResult
    func startOverRefusals() async -> StartOver {
        let answer = await refusals.startOver()
        await loadRefusals()
        return answer
    }

    @discardableResult
    func startOverHomebrewDeletions() async -> StartOver {
        let answer = await deletions.startOver()
        await loadHomebrewDeletions()
        return answer
    }

    var historyFile: URL { log.url }
    var refusalsFile: URL { refusals.url }
    var homebrewDeletionsFile: URL { deletions.url }

    private func loadRefusals() async {
        await showRefusals(await refusals.load())
    }

    private func loadHomebrewDeletions() async {
        deletionChange += 1
        let change = deletionChange
        let read = await deletions.load()
        // A read older than one still on its way is dropped, as for the refusals.
        guard change == deletionChange else { return }
        homebrewDeletionProblem = read.problem
        let entries = read.records ?? []
        guard entries != homebrewDeletions else { return }
        homebrewDeletions = entries
        homebrewSearchKeys = Dictionary(entries.map { ($0.id, $0.searchKey) }) { first, _ in first }
        checkedHomebrewDeletions.formIntersection(entries.map(\.id))
        revision += 1
    }

    private func showRefusals(
        _ read: (records: [RefusalRecord]?, problem: RefusalLogProblem?, noLongerListed: Int)
    ) async {
        refusalProblem = read.problem
        if refusalsNoLongerListed != read.noLongerListed {
            if toldRefusalsNoLongerListed == nil {
                toldRefusalsNoLongerListed = defaults.integer(forKey: SettingsKey.toldRefusalsNoLongerListed)
            }
            refusalsNoLongerListed = read.noLongerListed
        }
        refusalChange += 1
        let change = refusalChange
        let records = read.records ?? []
        // The refusals listed already, read again, change nothing; an older listing still on its way is dropped.
        guard records != listedRefusals else { return }
        let listed = await Self.listed(records)
        guard change == refusalChange else { return }
        listedRefusals = records
        refusalBatches = listed.batches
        refusalSearchKeys = listed.searchKeys
        revision += 1
    }

    /// Records a removal from one place in History, as one entry. When Peel wrote the source itself, pass it in
    /// English along with a `sourceKey`, so History can show it in the user's language (see
    /// `RemovalRecord.sourceKey`). An item missing from `sizes` is recorded as unknown.
    func record(
        _ result: TrashResult,
        tool: Tool,
        source: String,
        sourceKey: String? = nil,
        sizes: [URL: Int64],
        sharingStorage: Set<URL> = [],
        unasked: Unasked? = nil
    ) async {
        var removal = RemovalInProgress()
        await record(
            result,
            part: RemovalPart(source: source, sourceKey: sourceKey, tool: tool.rawValue),
            sizes: sizes,
            sharingStorage: sharingStorage,
            in: &removal
        )
        await finish(removal, unasked: unasked)
    }

    /// Runs `move` as one removal of `part`, whose items the journal keeps with the `sizes` the page measured, so a
    /// removal cut short comes back into History as `record` would have written it.
    func moving<Answer>(
        _ part: RemovalPart, sizes: [URL: Int64] = [:], sharingStorage: Set<URL> = [], _ move: () async -> Answer
    ) async -> Answer {
        let recorded = RecordedRemoval(batch: UUID(), part: part, sizes: sizes, sharingStorage: sharingStorage)
        return await RecordedRemoval.$current.withValue(recorded) { await move() }
    }

    func moving<Answer>(
        tool: Tool, source: String, sourceKey: String? = nil, sizes: [URL: Int64] = [:],
        sharingStorage: Set<URL> = [], _ move: () async -> Answer
    ) async -> Answer {
        await moving(
            RemovalPart(source: source, sourceKey: sourceKey, tool: tool.rawValue), sizes: sizes,
            sharingStorage: sharingStorage, move
        )
    }

    /// Records in History what one part of `removal` moved, and what it refused.
    func record(
        _ result: TrashResult,
        part: RemovalPart,
        sizes: [URL: Int64],
        sharingStorage: Set<URL> = [],
        in removal: inout RemovalInProgress
    ) async {
        // Written to History once, by `finish`: each write reads and writes all of History again. Until then the
        // journal holds what each part moved, under the removal and the part, so a stop leaves it in History all the
        // same.
        if !result.trashed.isEmpty {
            removal.records += part.records(
                of: result, sizes: sizes, sharingStorage: sharingStorage, batch: removal.batch
            )
        }
        // Refusals are logged whether or not anything moved: a removal where nothing moved is the one most worth a
        // record.
        await refusals.add(
            result.failures, source: part.source, sourceKey: part.sourceKey, tool: part.tool, batch: removal.refusals
        )
        if !result.failures.isEmpty {
            await loadRefusals()
        }
        await checkReadability()
    }

    /// Tells what `removal` moved once every part of it is recorded: the "Moved" of the bar, VoiceOver, the lifetime
    /// totals, and Undo.
    func finish(_ removal: RemovalInProgress, unasked: Unasked? = nil) async {
        guard await write(removal) else { return }
        let parts = RemovalPart.of(removal.records.map { ($0.date, $0.part) })
        let moved = RemovalBatch(id: removal.batch, parts: parts, date: .now, records: removal.records)
        justMoved = moved
        self.unasked = unasked
        announcing(moved.movedAnnouncement)
        stats?.reload()
        registerUndo(
            of: removal.records, title: RemovalBatch.undoTitle(of: parts, title: moved.title, records: removal.records)
        )
    }

    /// Writes what `removal` recorded to History, once. False when it recorded nothing.
    @discardableResult
    private func write(_ removal: RemovalInProgress) async -> Bool {
        guard !removal.records.isEmpty else { return false }
        let added = await log.add(removal.records)
        await apply(added)
        if added.records == nil { outcome?.noteHistoryCouldNotRecord() }
        return true
    }

    /// Makes the last batch undoable, as Finder does after a move to the Trash: Command-Z puts it back, and the
    /// Edit menu names it. Put Back in History does the same, and both refuse an item that has since left the Trash.
    private func registerUndo(of records: [RemovalRecord], title: String) {
        undoable = records.isEmpty ? nil : (records, title)
    }

    /// The apps a removal took without a question.
    struct Unasked {
        let apps: [InstalledApp]
        /// Whether macOS reset the privacy permissions of any of them, which Undo does not bring back.
        let resetsPermissions: Bool

        init?(
            among apps: [InstalledApp], movedBy result: TrashResult,
            resets: [(app: InstalledApp, result: PrivacyReset.Result)]
        ) {
            let moved = Set(result.trashed.map(\.originalURL))
            self.apps = apps.filter { moved.contains($0.url) }
            guard !self.apps.isEmpty else { return nil }
            resetsPermissions = resets.contains { $0.result == .reset && moved.contains($0.app.url) }
        }
    }

    /// The apps the last removal took without a question, and how many files went with them, while Undo can bring back
    /// all of it.
    var movedUnasked: (unasked: Unasked, files: Int)? {
        guard let unasked, let records = justMoved?.records, undoable?.records.count == records.count else {
            return nil
        }
        return (unasked, records.count - unasked.apps.count)
    }

    /// What the Edit menu shows, and nil when there is nothing to undo.
    var undoTitle: String? { undoable?.title }

    /// Why nothing may move to the Trash or back now: Peel is removing itself, the exclusions are not known, or History
    /// can't be read or written.
    var holdingReason: TrashFailure.Reason? {
        if removesPeel() { return .peelRemovesItself }
        guard knowsTheExclusions() else { return .guarded(.exclusionsNotKnown) }
        if isUnreadable { return .historyUnreadable }
        return writeProblem.map(TrashFailure.Reason.historyCannotBeWritten)
    }

    var mayMove: Bool { holdingReason == nil }

    /// Puts the last batch back. Nothing happens while another Put Back runs or none may, and the batch stays
    /// undoable: `restore` takes one at a time and would drop this one without a word.
    func undoLastRemoval() async {
        guard let undoable, !isRestoring, mayMove else { return }
        self.undoable = nil
        // What this run of Peel just moved and keeps in memory is no record anyone else could have written.
        let stayed = await restore(undoable.records, canUseHelper: canUseHelper, checkingSeals: false)
        // What stayed for a reason that can pass, such as the helper or something in its place, can be asked again,
        // unless another removal ended meanwhile, which is then the last.
        let again = stayed.filter { !$0.failure.isFinal }.map(\.record)
        if !again.isEmpty, self.undoable == nil { self.undoable = (again, undoable.title) }
    }

    /// Whether a Put Back brought back what `tool` moved since its page last asked. False the first time it asks.
    func needsRescanAfterPutBack(_ tool: Tool) -> Bool {
        listedAfterPutBack.needsRescan(tool.rawValue, at: putBacks)
    }

    /// Notes that `tool`'s page scanned again after the Put Back `count` names, once that scan landed.
    func rescannedAfterPutBack(_ tool: Tool, at count: Int) {
        listedAfterPutBack.scanned(tool.rawValue, at: count)
    }

    /// Takes the records `ids` names out of what Undo would put back, once they are back or gone from History.
    private func keepUndoable(without ids: Set<RemovalRecord.ID>) {
        guard let undoable, !ids.isEmpty else { return }
        let left = undoable.records.filter { !ids.contains($0.id) }
        guard left.count != undoable.records.count else { return }
        self.undoable = left.isEmpty ? nil : (left, undoable.title)
    }

    /// Shows the log's records, or keeps what is already on screen when the log was left untouched or holds the
    /// records listed already.
    private func apply(_ outcome: RemovalLogOutcome) async {
        problem = outcome.problem
        await checkReadability()
        if noLongerListed != outcome.noLongerListed {
            if toldNoLongerListed == nil {
                toldNoLongerListed = defaults.integer(forKey: SettingsKey.toldNoLongerListed)
            }
            noLongerListed = outcome.noLongerListed
        }
        guard let records = outcome.records else { return }
        // What left History since it was listed, as by `peel restore`, is no longer Undo's to put back.
        keepUndoable(without: Set(self.records.map(\.id)).subtracting(records.map(\.id)))
        listedChange += 1
        let change = listedChange
        guard let listed = await Self.listed(records, unless: self.records), change == listedChange else { return }
        self.records = records
        batches = listed.batches
        searchKeys = listed.searchKeys
        revision += 1
    }

    /// History's batches, newest first, and what a search looks through, or nil when `records` are those listed
    /// already. Worked out off the main actor, since History keeps up to `RemovalLog.maximumRecords` records.
    @concurrent
    private static func listed(
        _ records: [RemovalRecord], unless shown: [RemovalRecord]
    ) async -> (batches: [RemovalBatch], searchKeys: [RemovalBatch.ID: String])? {
        guard records != shown else { return nil }
        let batches = RemovalRecord.grouped(records).map { group in
            RemovalBatch(id: group.id, parts: group.parts, date: group.date, records: group.records)
        }
        let searchKeys = Dictionary(uniqueKeysWithValues: batches.map {
            ($0.id, searchKey(titles: $0.partTitles, names: $0.records.map(\.originalURL.lastPathComponent)))
        })
        return (batches, searchKeys)
    }

    /// What was refused, one removal to an entry, and what a search looks through, worked out off the main actor.
    @concurrent
    private static func listed(
        _ records: [RefusalRecord]
    ) async -> (batches: [RefusalBatch], searchKeys: [RefusalBatch.ID: String]) {
        let batches = RefusalRecord.grouped(records).map(RefusalBatch.init)
        let searchKeys = Dictionary(uniqueKeysWithValues: batches.map {
            ($0.id, searchKey(titles: $0.partTitles, names: $0.records.map(\.url.lastPathComponent)))
        })
        return (batches, searchKeys)
    }

    /// Puts `records` back and answers what stayed, each with why. What stayed is told by the app wherever the person
    /// is by then, since a Put Back can outlast the page that asked, and each reason stays under its row.
    @discardableResult
    func restore(
        _ records: [RemovalRecord], canUseHelper: Bool, confirmed: Set<GuardedPlace> = [],
        checkingSeals: Bool = true
    ) async -> [(record: RemovalRecord, failure: RestoreFailure)] {
        // One restore at a time, however often it is asked for: two rounds over the same records would each
        // report the items the other put back as already there.
        guard !isRestoring, mayMove else { return [] }
        isRestoring = true
        defer { isRestoring = false }
        return await QuitGuard.shared.run {
            var restored: Set<UUID> = []
            var problems: [RemovalRecord.ID: RestoreFailure] = [:]
            var stayed: [(record: RemovalRecord, failure: RestoreFailure)] = []
            let disks = await MountedDisks.read()
            await HistorySeal.answered()
            let seal = HistorySeal.current
            // A record Peel didn't write moves nothing.
            let seals = checkingSeals
                ? await SealAnswers.of(records, by: seal, on: disks, confirmed: confirmed) : SealAnswers()
            let held = records.compactMap { record in seals.refusals[record.id].map { (record, $0) } }
            for (record, failure) in held {
                problems[record.id] = failure
                stayed.append((record, failure))
            }
            let history = self.records
            let asked = records.filter { seals.refusals[$0.id] == nil }
            let going = asked.map { $0.located(on: disks) }
                .withTheFoldersTheyLeft(in: history.map { $0.located(on: disks) })
            // A folder taken along is read from History's file, so it comes only when its own seal lets it.
            let along = Set(going.map(\.id)).subtracting(asked.map(\.id))
            let theirSeals = await SealAnswers.of(
                history.filter { along.contains($0.id) }, by: seal, on: disks, confirmed: confirmed
            )
            let ordered = going.filter { theirSeals.refusals[$0.id] == nil }.inPutBackOrder
            let unchecked = seals.unchecked.union(theirSeals.unchecked)
            let answers = await restoring(
                ordered.map(\.trashedItem), canUseHelper,
                UncheckedItems(ordered.filter { unchecked.contains($0.id) }.map(\.trashedItem), confirmed: confirmed)
            )
            for (record, answer) in zip(ordered, answers.failures) {
                if let failure = answer {
                    problems[record.id] = failure
                    stayed.append((record, failure))
                } else {
                    restored.insert(record.id)
                }
            }
            // What made room goes into History under the same part, so it can come back too.
            var aside = RemovalInProgress()
            for (record, movedAside) in zip(ordered, answers.movedAside) {
                guard let movedAside else { continue }
                let size = await FileSize.reclaimableSize(of: movedAside.trashedURL)
                let sizes = size.map { [movedAside.originalURL: $0] } ?? [:]
                await self.record(TrashResult(trashed: [movedAside]), part: record.part, sizes: sizes, in: &aside)
            }
            await write(aside)
            for record in ordered + held.map(\.0) {
                failures[record.id] = problems[record.id]
            }
            if !stayed.isEmpty || !answers.jobsNotStarted.isEmpty {
                outcome?.reportPutBack(stayed.map {
                    RemovalOutcome.PutBackFailure(url: $0.record.originalURL, failure: $0.failure)
                }, of: ordered.count + held.count, jobsNotStarted: answers.jobsNotStarted)
            }
            selectedIDs.subtract(restored)
            if !restored.isEmpty {
                keepUndoable(without: restored)
                putBacks += 1
                await apply(await log.remove(restored))
                trashLooks += 1
                // A move is announced, and so is its undoing: the rows only vanish from the list.
                announcing(AttributedString(localized: "Put back ^[\(restored.count) item](inflect: true)."))
            }
            return stayed
        }
    }

    /// The guarded places `records` would put items back into from records Peel can't check, and how many items
    /// those are, which the person is asked about first.
    func guardedPlaces(among records: [RemovalRecord]) async -> (places: [GuardedPlace], items: Int) {
        await HistorySeal.answered()
        let seals = await SealAnswers.of(records, by: HistorySeal.current, on: MountedDisks.read())
        let places = records.compactMap { record -> GuardedPlace? in
            guard case .guardedPlace(let place)? = seals.refusals[record.id] else { return nil }
            return place
        }
        var seen: Set<GuardedPlace> = []
        return (places.filter { seen.insert($0).inserted }, places.count)
    }

    /// Removes `records` from History, unless removals are held. The page offers this for items that have left the
    /// Trash.
    func forget(_ records: [RemovalRecord]) async {
        guard mayMove else { return }
        keepUndoable(without: Set(records.map(\.id)))
        let outcome = await log.remove(Set(records.map(\.id)))
        await apply(outcome)
        selectedIDs.subtract(records.map(\.id))
        if !records.isEmpty, outcome.records != nil {
            announcing(AttributedString(localized: "Forgot ^[\(records.count) item](inflect: true)."))
        }
    }

    /// Forgets what `found` names that has still left the Trash, looked at again: while its question was open, an item
    /// can have come back to the Trash, or stopped being visible.
    func forgetWhatLeftTheTrash(_ found: LeftTheTrash) async {
        await forget(await RemovalStanding.stillGone(found.records))
    }

    /// Forgets what has still left the Trash among `found`, and the Not Moved `entries` and Homebrew's `deleted` whole,
    /// then clears the checks. Nothing on the Mac changes: what is still in the Trash stays listed, with Put Back.
    func forgetChecked(
        _ found: LeftTheTrash, entries: Set<RefusalBatch.ID>, deleted: Set<HomebrewDeletion.ID> = []
    ) async {
        guard mayMove else { return }
        if !found.records.isEmpty {
            await forgetWhatLeftTheTrash(found)
        }
        if !entries.isEmpty, await refusals.forget(batches: entries) {
            await loadRefusals()
            announcing(AttributedString(localized: "Forgot ^[\(entries.count) entry](inflect: true) under Not Moved."))
        }
        if !deleted.isEmpty, await deletions.forget(deleted) {
            await loadHomebrewDeletions()
            announcing(AttributedString(localized: "Forgot ^[\(deleted.count) entry](inflect: true) under Deleted by Homebrew."))
        }
        checkedRemovals = []
        checkedRefusals = []
        checkedHomebrewDeletions = []
    }

    func toggleChosen(
        in removals: [RemovalBatch], _ entries: [RefusalBatch], _ deletions: [HomebrewDeletion]
    ) -> Bool {
        guard let selection else { return false }
        if removals.contains(where: { $0.id == selection }) {
            checkedRemovals.formSymmetricDifference([selection])
        } else if entries.contains(where: { $0.id == selection }) {
            checkedRefusals.formSymmetricDifference([selection])
        } else if deletions.contains(where: { $0.id == selection }) {
            checkedHomebrewDeletions.formSymmetricDifference([selection])
        } else {
            return false
        }
        return true
    }

    func isSelected(_ record: RemovalRecord) -> Bool {
        selectedIDs.contains(record.id)
    }

    func setSelected(_ isSelected: Bool, _ record: RemovalRecord) {
        if isSelected {
            selectedIDs.insert(record.id)
        } else {
            selectedIDs.remove(record.id)
        }
    }


    /// A batch's part titles and the name of each item in it, joined into one string, so a search makes one call
    /// per batch rather than one per record.
    nonisolated private static func searchKey(titles: [String], names: [String]) -> String {
        (titles + names).joined(separator: "\n")
    }

}
