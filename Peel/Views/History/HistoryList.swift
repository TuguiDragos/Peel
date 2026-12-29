import AppKit
import PeelCore
import SwiftUI

struct HistoryList: View {
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(LifetimeStats.self) private var stats
    @State private var searchText = ""
    /// What the search found, worked out off the main actor, since a removal's key names every item in it. Kept while
    /// the next answer is worked out.
    @State private var found: Found?
    /// How many items of each removal have left the Trash, once Peel has looked: each row's badge and Select What
    /// Left the Trash read it.
    @State private var gone: [RemovalBatch.ID: Int]?

    private struct Found {
        let batches: [RemovalBatch]
        let refusals: [RefusalBatch]
        let deletions: [HomebrewDeletion]
    }

    /// What starts the search again: other words, or other lists.
    private struct Search: Hashable {
        let text: String
        let revision: Int
    }

    private var batches: [RemovalBatch] {
        searchText.isEmpty ? history.batches : found?.batches ?? history.batches
    }

    private var refusals: [RefusalBatch] {
        searchText.isEmpty ? history.refusalBatches : found?.refusals ?? history.refusalBatches
    }

    private var deletions: [HomebrewDeletion] {
        searchText.isEmpty ? history.homebrewDeletions : found?.deletions ?? history.homebrewDeletions
    }

    private var hasNotices: Bool {
        history.shownProblem != nil || history.refusalProblem != nil || history.homebrewDeletionProblem != nil
            || history.untoldNoLongerListed != nil || history.untoldRefusalsNoLongerListed != nil
            || !history.untoldSetAsideCopies.isEmpty || !history.untoldSetAsideJournals.isEmpty
    }

    /// Whether a section shows its heading, read from what History holds and never from what a search leaves: a new
    /// margin builds the list again, which takes the focus from the search field.
    private var showsSectionHeadings: Bool {
        let listsAbove = !history.batches.isEmpty || !history.refusalBatches.isEmpty
        return !history.batches.isEmpty && !history.refusalBatches.isEmpty
            || listsAbove && !history.homebrewDeletions.isEmpty
    }

    /// What the page says under each count of older removals left out, with the limit that left them out.
    static var historyKeepsItsLatest: String {
        String(inflecting: "It keeps only its latest removals, up to ^[\(RemovalLog.maximumRecords) item](inflect: true). What the older ones moved is still in the Trash unless you emptied it.")
    }

    static var notMovedKeepsItsLatest: String {
        String(inflecting: "It keeps only its latest removals, up to ^[\(RefusalLog.maximumRecords) item](inflect: true). What the older ones could not move stayed where it was.")
    }

    var body: some View {
        @Bindable var history = history
        // Filtered once per body, since the list and the overlay both use the result.
        let listed = batches
        let refused = refusals
        let deleted = deletions

        List(selection: $history.selection) {
            ForEach(listed) { batch in
                HistoryBatchRow(
                    batch: batch, left: Self.leftKind(gone: gone?[batch.id] ?? 0, of: batch.records.count)
                )
            }
            .listRows(lined: false)
            // What the list starts with has no heading.
            if listed.isEmpty {
                ForEach(refused) { RefusalBatchRow(batch: $0) }
                    .listRows(lined: false)
            } else if !refused.isEmpty {
                Section {
                    ForEach(refused) { RefusalBatchRow(batch: $0) }
                        .listRows(lined: false)
                } header: {
                    Text("Not Moved")
                }
            }
            if listed.isEmpty, refused.isEmpty {
                ForEach(deleted) { HomebrewDeletionRow(entry: $0) }
                    .listRows(lined: false)
            } else if !deleted.isEmpty {
                Section {
                    ForEach(deleted) { HomebrewDeletionRow(entry: $0) }
                        .listRows(lined: false)
                } header: {
                    Text(HomebrewDeletion.heading)
                }
            }
        }
        .accessibilityLabel(Text(Tool.history.title))
        .onSpace { history.toggleChosen(in: listed, refused, deleted) }
        .scrollBarBelowSectionHeaders(showsSectionHeadings)
        .edgeBar(.bottom) {
            let removals = listed.filter { history.checkedRemovals.contains($0.id) }
            let entries = refused.filter { history.checkedRefusals.contains($0.id) }
            let homebrew = deleted.filter { history.checkedHomebrewDeletions.contains($0.id) }
            if !removals.isEmpty || !entries.isEmpty || !homebrew.isEmpty {
                ForgetCheckedBar(removals: removals, entries: entries, deletions: homebrew)
            }
        }
        .focusedSceneValue(
            \.selectRows,
            listed.isEmpty && refused.isEmpty && deleted.isEmpty ? nil : selectCommands(listed, refused, deleted)
        )
        .overlay {
            emptyView(Self.emptyState(
                hasLoaded: history.hasLoaded, isKnownEmpty: history.isKnownEmpty,
                listsNothing: listed.isEmpty && refused.isEmpty && deleted.isEmpty, isSearching: !searchText.isEmpty
            ))
        }
        .scanState(
            history.hasLoaded ? .content : .scanning(.walk), wait: history.wait,
            rows: (history.batches.map(\.id) + history.refusalBatches.map(\.id) + history.homebrewDeletions.map(\.id))
                .map(AnyHashable.init)
        ) {
            EmptyView()
        } skeleton: {
            HistorySkeleton()
        }
        .rowsAtLeast(44)
        .remembersSkeletonShape(of: .history) {
            history.hasLoaded
                ? SkeletonShapes.counted(
                    [history.batches.count, history.refusalBatches.count, history.homebrewDeletions.count]
                )
                : nil
        }
        .columnSearch(
            text: $searchText, prompt: "Search History",
            when: !history.batches.isEmpty || !history.refusalBatches.isEmpty || !history.homebrewDeletions.isEmpty
                || !history.hasLoaded && SkeletonShapes.listed(0..<3, of: .history)
        )
        .edgeBar(.top) {
            VStack(spacing: 8) {
                if let problem = history.shownProblem {
                    HistoryProblemNotice(problem: problem)
                        .transition(.opacity)
                }
                if let problem = history.refusalProblem {
                    RefusalProblemNotice(problem: problem)
                        .transition(.opacity)
                }
                if let problem = history.homebrewDeletionProblem {
                    HomebrewDeletionProblemNotice(problem: problem)
                        .transition(.opacity)
                }
                let copies = history.untoldSetAsideCopies
                if !copies.isEmpty {
                    Notice(
                        title: Text("Peel kept ^[\(copies.count) copy](inflect: true) of History it could not read"),
                        detail: Text("It started History again and kept those files beside it. What their removals moved is in the Trash unless you emptied it."),
                        kind: .note
                    ) {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(copies) }
                    }
                    .transition(.opacity)
                }
                let journals = history.untoldSetAsideJournals
                if !journals.isEmpty {
                    JournalSetAsideNotice(copies: journals, isANote: true)
                        .transition(.opacity)
                }
                // Said once: the page has said it when it goes away.
                if let count = history.untoldNoLongerListed {
                    Notice(
                        title: Text("History no longer lists ^[\(count) older removal](inflect: true)"),
                        detail: Text(verbatim: Self.historyKeepsItsLatest),
                        kind: .note
                    ) { EmptyView() }
                    .transition(.opacity)
                    .onDisappear { history.tellNoLongerListed(count) }
                }
                if let count = history.untoldRefusalsNoLongerListed {
                    Notice(
                        title: Text("Not Moved no longer lists ^[\(count) older removal](inflect: true)"),
                        detail: Text(verbatim: Self.notMovedKeepsItsLatest),
                        kind: .note
                    ) { EmptyView() }
                    .transition(.opacity)
                    .onDisappear { history.tellRefusalsNoLongerListed(count) }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, hasNotices ? 8 : 0)
            .motion(.settle, .movement, value: history.shownProblem != nil)
            .motion(.settle, .movement, value: history.refusalProblem != nil)
            .motion(.settle, .movement, value: history.homebrewDeletionProblem != nil)
            .motion(.settle, .movement, value: history.untoldNoLongerListed != nil)
            .motion(.settle, .movement, value: history.untoldSetAsideCopies.isEmpty)
            .motion(.settle, .movement, value: history.untoldSetAsideJournals.isEmpty)
        }
        .navigationTitle(Text(Tool.history.title))
        // Every tool has a button in the toolbar, so the window keeps one height from page to page.
        .toolbar {
            ToolbarItem {
                Menu {
                    Button("Select What Left the Trash") {
                        Self.selectWhatLeftTheTrash(among: listed, gone: gone, in: history)
                    }
                    .disabled(Self.whatLeftTheTrash(among: listed, gone: gone).isEmpty)
                    Button("Select All") { check(listed, refused, deleted) }
                    Button("Deselect All") { uncheck() }
                } label: {
                    ToolbarMenuLabel(title: "Select", systemImage: "checklist")
                }
                .disabled(listed.isEmpty && refused.isEmpty && deleted.isEmpty)
            }
            ToolbarItem {
                RescanButton(title: "Reload") {
                    await history.reload()
                }
            }
        }
        .task {
            await history.load()
        }
        .task(id: Self.look(in: history)) {
            let left = await RemovalStanding.leftTheTrash(history.records)
            guard !Task.isCancelled else { return }
            gone = Self.gone(in: left)
        }
        .task(id: Search(text: searchText, revision: history.revision)) {
            guard !searchText.isEmpty else {
                found = nil
                return
            }
            guard let batches = await SearchText.matching(searchText, among: history.batches, keys: history.searchKeys),
                  let refusals = await SearchText.matching(
                      searchText,
                      among: history.refusalBatches,
                      keys: history.refusalSearchKeys
                  ),
                  let deletions = await SearchText.matching(
                      searchText,
                      among: history.homebrewDeletions,
                      keys: history.homebrewSearchKeys
                  )
            else { return }
            found = Found(batches: batches, refusals: refusals, deletions: deletions)
        }
    }

    @ViewBuilder private func emptyView(_ state: EmptyState?) -> some View {
        switch state {
        case .noRemovals:
            // Put Back and Forget can empty a History Peel did write to.
            ContentUnavailableView(
                stats.hasCleaned || history.noLongerListed > 0 ? "No Removals" : "Nothing Removed Yet",
                systemImage: "clock.arrow.circlepath",
                description: Text("What you move to the Trash with Peel shows up here, and can be put back while it’s still in the Trash.")
            )
        case .nothingFound:
            ContentUnavailableView.search(text: searchText)
        case .loading, nil:
            EmptyView()
        }
    }
}

extension HistoryList {
    static let unreadableNote: LocalizedStringResource = "Peel removes nothing until it can read History or you start over, so that everything it moves can be put back. Starting over keeps the old file beside the new one, and what it lists comes back only from the Trash in Finder."

    static let journalSetAside: LocalizedStringResource = "A removal may be missing from History"
    static let journalSetAsideNote: LocalizedStringResource = "Peel could not read its record of a removal under way. Peel kept that file aside. If a removal was cut short, what it moved is in the Trash but is not listed here: you can drag it back out in Finder."

    /// What the page shows in place of its list.
    enum EmptyState {
        case loading
        case noRemovals
        case nothingFound
    }

    static func emptyState(hasLoaded: Bool, isKnownEmpty: Bool, listsNothing: Bool, isSearching: Bool) -> EmptyState? {
        if !hasLoaded { return .loading }
        if isKnownEmpty { return .noRemovals }
        return listsNothing && isSearching ? .nothingFound : nil
    }

    /// What starts the look at what left the Trash again: other lists, or the Trash looked at again, as when Peel
    /// comes forward once the Trash was emptied, which changes nothing History lists.
    struct Look: Hashable {
        let revision: Int
        let trashLooks: Int
    }

    static func look(in history: RemovalHistoryStore) -> Look {
        Look(revision: history.revision, trashLooks: history.trashLooks)
    }

    /// How much of a removal has left the Trash, which its row says.
    enum LeftKind {
        case all, part
    }

    static func leftKind(gone: Int, of total: Int) -> LeftKind? {
        guard gone > 0 else { return nil }
        return gone >= total ? .all : .part
    }

    static func gone(in left: LeftTheTrash) -> [RemovalBatch.ID: Int] {
        Dictionary(grouping: left.records, by: \.batch).mapValues(\.count)
    }

    /// The removals among `listed` something has left the Trash from, all of it or a part: Forget takes from a
    /// removal only what has left. None until Peel has looked.
    static func whatLeftTheTrash(
        among listed: [RemovalBatch], gone: [RemovalBatch.ID: Int]?
    ) -> some Collection<RemovalBatch> {
        listed.lazy.filter { gone?[$0.id] != nil }
    }

    /// Select What Left the Trash: after it exactly those removals are checked, and nothing under Not Moved.
    static func selectWhatLeftTheTrash(
        among listed: [RemovalBatch], gone: [RemovalBatch.ID: Int]?, in history: RemovalHistoryStore
    ) {
        history.checkedRemovals = Set(whatLeftTheTrash(among: listed, gone: gone).map(\.id))
        history.checkedRefusals = []
        history.checkedHomebrewDeletions = []
    }

    private func check(_ removals: [RemovalBatch], _ entries: [RefusalBatch], _ deleted: [HomebrewDeletion]) {
        history.checkedRemovals.formUnion(removals.map(\.id))
        history.checkedRefusals.formUnion(entries.map(\.id))
        history.checkedHomebrewDeletions.formUnion(deleted.map(\.id))
    }

    private func uncheck() {
        history.checkedRemovals = []
        history.checkedRefusals = []
        history.checkedHomebrewDeletions = []
    }

    /// The Select menu's commands in the Edit menu, which the keyboard reaches, for what the list shows.
    private func selectCommands(
        _ removals: [RemovalBatch], _ entries: [RefusalBatch], _ deleted: [HomebrewDeletion]
    ) -> SelectCommands {
        let isAnyChecked = removals.contains { history.checkedRemovals.contains($0.id) }
            || entries.contains { history.checkedRefusals.contains($0.id) }
            || deleted.contains { history.checkedHomebrewDeletions.contains($0.id) }
        let gone = gone
        return SelectCommands(
            part: MenuCommand(
                title: "Select What Left the Trash",
                isEnabled: !Self.whatLeftTheTrash(among: removals, gone: gone).isEmpty
            ) { Self.selectWhatLeftTheTrash(among: removals, gone: gone, in: history) },
            all: MenuCommand(title: "Select All", isEnabled: true) { check(removals, entries, deleted) },
            none: MenuCommand(title: "Deselect All", isEnabled: isAnyChecked) { uncheck() }
        )
    }
}

private struct HistoryProblemNotice: View {
    @Environment(RemovalHistoryStore.self) private var history
    let problem: RemovalLogProblem

    var body: some View {
        switch problem {
        case .damaged(let setAside):
            Notice(
                title: Text("History was damaged"),
                detail: Text("Peel kept the old file and continued with what it could still read. Items already in the Trash are still there: you can drag them back out in Finder.")
            ) {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([setAside])
                }
            }
        case .unreadable(let why):
            Notice(
                title: Text("Peel couldn’t read History"),
                detail: Text(
                    verbatim: why.said(after: String(localized: HistoryList.unreadableNote), about: history.historyFile)
                )
            ) {
                StartOverButton(file: history.historyFile, startedOver: "Started History over.") {
                    await history.startOver()
                }
            }
        case .couldNotRecord(let why):
            Notice(
                title: Text("The last removal couldn’t be recorded"),
                detail: Text(verbatim: why.said(after: String(localized: "The items are in the Trash. You can drag them back out in Finder."), about: history.historyFile))
            ) { EmptyView() }
        case .couldNotUpdate(let why):
            Notice(
                title: Text("History couldn’t be updated"),
                detail: Text(verbatim: why.said(after: String(localized: "What you put back or forgot may still be listed here, because the record couldn’t be saved."), about: history.historyFile))
            ) { EmptyView() }
        case .journalSetAside(let setAside):
            JournalSetAsideNotice(copies: [setAside])
        }
    }
}

private struct JournalSetAsideNotice: View {
    let copies: [URL]
    var isANote = false

    var body: some View {
        Notice(
            title: Text(HistoryList.journalSetAside),
            detail: Text(HistoryList.journalSetAsideNote),
            kind: isANote ? .note : .problem
        ) {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(copies) }
        }
    }
}

/// What kept the list under Not Moved from being read or saved.
private struct RefusalProblemNotice: View {
    @Environment(RemovalHistoryStore.self) private var history
    let problem: RefusalLogProblem

    var body: some View {
        switch problem {
        case .damaged(let setAside):
            Notice(
                title: Text("The Not Moved list was damaged"),
                detail: Text("Peel kept the old file and continued with what it could still read.")
            ) {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([setAside])
                }
            }
        case .unreadable(let why):
            Notice(
                title: Text("The Not Moved list can’t be read"),
                detail: Text(verbatim: why.said(after: String(localized: "Peel adds nothing to this list until it can be read or you start it over, since it is the only record of what stayed. Starting over keeps the old file beside a new one."), about: history.refusalsFile))
            ) {
                StartOverButton(file: history.refusalsFile, startedOver: "Started the Not Moved list over.") {
                    await history.startOverRefusals()
                }
            }
        case .couldNotRecord(let why):
            Notice(
                title: Text("The Not Moved list couldn’t be saved"),
                detail: Text(verbatim: why.said(after: String(localized: "What stayed in the last removal is where it was, but it isn’t listed here."), about: history.refusalsFile))
            ) { EmptyView() }
        }
    }
}

struct HistoryBatchRow: View {
    @Environment(RemovalHistoryStore.self) private var history
    let batch: RemovalBatch
    let left: HistoryList.LeftKind?

    private var isChecked: Binding<Bool> {
        Binding(
            get: { history.checkedRemovals.contains(batch.id) },
            set: { isOn in
                if isOn { history.checkedRemovals.insert(batch.id) } else { history.checkedRemovals.remove(batch.id) }
            }
        )
    }

    var body: some View {
        HStack(spacing: 10) {
            NativeCheckbox(isOn: isChecked, label: batch.title, help: String(localized: "Select to forget it in History"))
            row
        }
    }

    private var row: some View {
        ToolRow(systemImage: batch.tool?.systemImage ?? "clock.arrow.circlepath") {
            Text(verbatim: batch.title)
                .lineLimit(1)
                .truncationMode(.middle)
        } details: {
            HStack(spacing: 6) {
                Text("^[\(batch.records.count) item](inflect: true)")
                Text(verbatim: batch.size.text)
                    .monospacedDigit()
                TimelineView(.everyMinute) { _ in
                    Text(batch.date, format: .sinceNow)
                }
                    .help(Text(batch.date, format: .dateTime.day().month(.wide).year().hour().minute()))
            }
            .lineLimit(1)
        } iconMark: {
            if let left {
                LeftTheTrashMark(kind: left)
            }
        }
    }
}

/// What a removal's row shows once something it moved has left the Trash: a small symbol on the corner of the row's
/// own, since the row has no room to keep the words whole in every language. VoiceOver and the pointer's help say them.
struct LeftTheTrashMark: View {
    @Environment(\.backgroundProminence) private var prominence
    let kind: HistoryList.LeftKind

    static func words(for kind: HistoryList.LeftKind) -> LocalizedStringResource {
        switch kind {
        case .all: "Left the Trash"
        case .part: "Partly left the Trash"
        }
    }

    var body: some View {
        let words = Text(Self.words(for: kind))
        Image(systemName: "trash.slash.fill")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(prominence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .centeredOnPixels(minWidth: 18, minHeight: 18)
            .background { Circle().inset(by: 1.5).fill(.quaternary) }
            .accessibilityLabel(words)
            .help(words)
    }
}

/// One removal's refusals: what Peel was asked to move and did not.
private struct RefusalBatchRow: View {
    @Environment(RemovalHistoryStore.self) private var history
    let batch: RefusalBatch

    private var isChecked: Binding<Bool> {
        Binding(
            get: { history.checkedRefusals.contains(batch.id) },
            set: { isOn in
                if isOn { history.checkedRefusals.insert(batch.id) } else { history.checkedRefusals.remove(batch.id) }
            }
        )
    }

    var body: some View {
        HStack(spacing: 10) {
            NativeCheckbox(isOn: isChecked, label: batch.title, help: String(localized: "Select to forget it in History"))
            row
        }
    }

    private var row: some View {
        ToolRow(systemImage: "nosign") {
            Text(verbatim: batch.title)
                .lineLimit(1)
                .truncationMode(.middle)
        } details: {
            HStack(spacing: 6) {
                Text("^[\(batch.records.count) item](inflect: true) not moved")
                TimelineView(.everyMinute) { _ in
                    Text(batch.date, format: .sinceNow)
                }
                    .help(Text(batch.date, format: .dateTime.day().month(.wide).year().hour().minute()))
            }
            .lineLimit(1)
        }
    }
}

/// History while it is read for the first time: its removals, then what was not moved, then what Homebrew deleted, as
/// many as last time.
private struct HistorySkeleton: View {
    var body: some View {
        let removals = SkeletonShapes.part(0, of: .history, fresh: Array(repeating: 0, count: 12))
        let refusals = SkeletonShapes.part(1, of: .history, fresh: [])
        let deletions = SkeletonShapes.part(2, of: .history, fresh: [])
        SkeletonList {
            ForEach(removals, content: row)
                .listRows(lined: false)
            if removals.isEmpty {
                ForEach(refusals, content: row)
                    .listRows(lined: false)
            } else if !refusals.isEmpty {
                Section {
                    ForEach(refusals, content: row)
                        .listRows(lined: false)
                } header: {
                    SkeletonText(String(localized: "Not Moved"))
                }
            }
            if removals.isEmpty, refusals.isEmpty {
                ForEach(deletions, content: row)
                    .listRows(lined: false)
            } else if !deletions.isEmpty {
                Section {
                    ForEach(deletions, content: row)
                        .listRows(lined: false)
                } header: {
                    SkeletonText(String(localized: HomebrewDeletion.heading))
                }
            }
        }
        .scrollBarBelowSectionHeaders(
            !removals.isEmpty && !refusals.isEmpty || (!removals.isEmpty || !refusals.isEmpty) && !deletions.isEmpty
        )
    }

    private func row(_ row: SkeletonRow) -> some View {
        HStack(spacing: 10) {
            NativeCheckbox(isOn: .constant(false), label: "")
                .drawnInSkeleton(cornerRadius: 3.5)
            SkeletonToolRow(row: row, hasFigure: false)
        }
    }
}
