import PeelCore
import SwiftUI

/// The files a search found, and every state of the search, in the list column.
struct FileSearchList: View {
    @Environment(SelectionCarrier.self) private var carrier
    @Environment(FileSearchLibrary.self) private var search
    @Environment(ExclusionsStore.self) private var exclusions
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(HomeModel.self) private var home
    @State private var isShowingFilters = false

    static let mayMissFiles: LocalizedStringResource = "Without Full Disk Access, files in folders such as Documents may be missing here."

    static var capWords: String {
        String(inflecting: "Peel lists at most ^[\(FileSearch.maximumResults) file](inflect: true): the largest first, with what apps keep in a Library folder last. Narrow the search to see the rest.")
    }

    var body: some View {
        @Bindable var search = search

        List(selection: $search.chosen) {
            RemovalsHeldBanner()
            ScanResults(skeleton: { FileSearchSkeleton.Limit() }) {
                // Says the limit rather than counting the rows, since exclusions added after the search take files
                // out of the list, and can empty it, while the rest stays unlisted.
                if search.results?.isTruncated == true {
                    FileSearchNote(kind: .limit)
                }
            }
            if !search.selection.outside.isEmpty {
                OutsideTheSearchLine(
                    count: search.selection.outside.count, isKept: search.keepsWhatIsOutside,
                    keep: { search.keepWhatIsOutside() }, deselect: { search.deselectWhatIsOutside() }
                )
                .listRowSeparator(.hidden)
            }
            ScanResults(skeleton: { FileSearchSkeleton.Rows() }) {
                if let results = search.results, !results.files.isEmpty {
                    ClosedPlacesNotice(needsFullDiskAccess: results.needsFullDiskAccess, staysClosed: false)
                    if !results.leftOut.isEmpty {
                        FileSearchNote(kind: .leftOut(results.leftOut, syncedBy: results.syncedBy))
                    }
                    if !results.unindexedDisks.isEmpty {
                        FileSearchNote(kind: .notIndexed(results.unindexedDisks))
                    }
                    if !results.staleDisks.isEmpty {
                        FileSearchNote(kind: .stale(results.staleDisks))
                    }
                }
                if let results = search.results, !results.files.isEmpty {
                    let list = search.selection.rows(showing: results.files, recommended: search.recommendedURLs)
                    if Self.isOnlyToRead(list, files: results.files) {
                        FoundOnThisMacSection(count: results.files.count, size: SizeTotal(results.files.map(\.size))) {
                            files(results.files, isReadOnly: true)
                        }
                    } else {
                        Section {
                            files(results.files, isReadOnly: false)
                        } header: {
                            SectionHeaderLine {
                                Text("Files")
                            } actions: {
                                SelectMenu(list: list, place: Text(Tool.fileSearch.title), selection: search)
                            }
                        }
                        // Disables the section, not the list, so the list still scrolls and the user can review the
                        // selection.
                        .disabled(search.isRemoving)
                    }
                }
            }
        }
        .accessibilityLabel(Text(Tool.fileSearch.title))
        .onKeyPress(.space) { search.toggleChosen() ? .handled : .ignored }
        .scrollBarBelowSectionHeaders()
        .scanState(
            keepingHeader: phase, scan: search.scanRun,
            rows: search.results?.files.map { AnyHashable($0.id) }
        ) {
            if search.results == nil {
                ContentUnavailableView(
                    "Search for Files",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text("Type a name, or choose a kind or size in Filters.")
                )
            } else if search.results?.didRun == false {
                ContentUnavailableView(
                    "Spotlight Didn’t Answer",
                    systemImage: "exclamationmark.magnifyingglass",
                    description: Text("Peel asked Spotlight and got no answer, so it can’t say what is on this Mac. Try the search again.")
                )
            } else if let results = search.results, results.files.isEmpty {
                let disks = results.unindexedDisks.formatted(.list(type: .and))
                if results.isNothingIndexed {
                    ContentUnavailableView(
                        "Not Indexed by Spotlight",
                        systemImage: "magnifyingglass",
                        description: Text("Spotlight isn’t indexing \(disks), so File Search can’t find anything there. To search a disk, remove it from System Settings > Spotlight > Search Privacy if it is listed there, or turn its indexing on in Terminal with `sudo mdutil -i on` and its path.")
                    )
                } else if !results.leftOut.isEmpty {
                    ContentUnavailableView {
                        Label("All Results Left Out", systemImage: "eye.slash")
                    } description: {
                        VStack(spacing: 8) {
                            LeftOutLines(leftOut: results.leftOut, syncedBy: results.syncedBy)
                            missingAccess(in: results)
                            if !results.unindexedDisks.isEmpty {
                                Text("Spotlight isn’t indexing \(disks), so File Search can’t find anything there.")
                            }
                        }
                    } actions: {
                        if results.needsFullDiskAccess {
                            EmptyStateActions { UnreadableFoldersActions(folders: [], needsFullDiskAccess: true) }
                        }
                    }
                } else {
                    // A search shows this only once it answered for the criteria as they are now.
                    let criteria = search.criteria
                    ContentUnavailableView {
                        Label("No Results", systemImage: "magnifyingglass")
                    } description: {
                        VStack(spacing: 8) {
                            missingAccess(in: results)
                            if !criteria.trimmedName.isEmpty {
                                Text("Check the spelling or try a new search.")
                            }
                            if criteria.narrowingFilters > 0 {
                                Text("The filters you chose may leave out what you’re looking for.")
                            }
                            Text("File Search finds only what Spotlight indexes, so a folder listed in System Settings > Spotlight > Search Privacy isn’t searched.")
                            if !results.unindexedDisks.isEmpty {
                                Text("Spotlight isn’t indexing \(disks), so File Search can’t find anything there.")
                            }
                            if !results.staleDisks.isEmpty {
                                Text("Spotlight has stopped updating its index of \(results.staleDisks.formatted(.list(type: .and))), as it does when a disk is full, so files added or changed since may be missing here.")
                            }
                            if criteria.scope == .computer {
                                Text("Network volumes aren’t searched.")
                            }
                        }
                    } actions: {
                        if results.needsFullDiskAccess || criteria.narrowingFilters > 0 {
                            EmptyStateActions {
                                UnreadableFoldersActions(folders: [], needsFullDiskAccess: results.needsFullDiskAccess)
                                if criteria.narrowingFilters > 0 {
                                    Button("Clear Filters") { search.criteria = criteria.clearingFilters() }
                                }
                            }
                        }
                    }
                }
            }
        } skeleton: {
            SkeletonList(opensThePage: MovesHeld.reason(exclusions: exclusions, history: history) == nil) {
                FileSearchSkeleton.Limit()
                // Keeps the room of the line the page shows between them, which shows through the skeleton.
                if !search.selection.outside.isEmpty {
                    OutsideTheSearchLine(
                        count: search.selection.outside.count, isKept: search.keepsWhatIsOutside, keep: {}, deselect: {}
                    )
                    .hidden()
                    .listRowSeparator(.hidden)
                }
                FileSearchSkeleton.Rows()
            }
            .scrollBarBelowSectionHeaders(true)
        }
        .remembersSkeletonShape(of: .fileSearch) {
            search.results.map { results in
                let list = search.selection.rows(showing: results.files, recommended: search.recommendedURLs)
                return FileSearchSkeleton.shape(
                    of: results, isOnlyToRead: Self.isOnlyToRead(list, files: results.files)
                )
            }
        }
        .edgeBar(.bottom) {
            if Self.offersItsBar(search) || carrier.movesSomething(from: Tool.fileSearch.page()) {
                RemovalBar(page: Tool.fileSearch.page(), isScanning: search.isSearching, scan: search.scanRun)
            } else if phase.work != nil, FileSearchSkeleton.hasItsBar {
                FloatingBarRoom()
            }
        }
        // Clearing the words stops the search too.
        .announcesScan(
            search.isSearching,
            found: search.summary,
            couldNotLook: search.results.flatMap(Self.message(for:)),
            wasStopped: search.scanRun.wasStopped || !search.criteria.isSearchable
        )
        // Here the column's search field is part of the search, so it is always shown.
        .columnSearch(text: $search.criteria.name, prompt: "Search Files", when: true)
        .navigationTitle(Text(Tool.fileSearch.title))
        .toolbar {
            ToolbarItem {
                let filters = search.criteria.narrowingFilters
                Button(
                    "Filters",
                    systemImage: filters > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle"
                ) { isShowingFilters = true }
                    .help(Text("Filters"))
                    .accessibilityValue(filters > 0 ? Text("^[\(filters) filter](inflect: true) on") : Text(verbatim: ""))
                    .popover(isPresented: $isShowingFilters, arrowEdge: .bottom) {
                        FileSearchForm()
                    }
            }
            ToolbarItem {
                RescanButton(
                    isDisabled: !search.criteria.isSearchable || search.isRemoving,
                    scan: search.scanRun
                ) {
                    await search.search()
                }
            }
        }
        .task(id: search.criteria) {
            guard search.criteria != search.searchedCriteria else { return }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await ScanRun.$isAskedFor.withValue(true) { await search.search() }
        }
        .task(id: exclusions.revision) {
            await search.leaveOut(exclusions.exclusions)
        }
        .onChange(of: home.fullDiskAccess) { _, access in
            guard access == .granted, search.results?.needsFullDiskAccess == true else { return }
            Task { await search.search() }
        }
    }

    /// True when the search found files and a click can select none of them, nor any kept from an earlier search: the
    /// list is then one to read, whose rows are still chosen for the column beside it.
    static func isOnlyToRead(_ list: SelectableRows<URL>, files: [FoundFile]) -> Bool {
        !files.isEmpty && list.selectable.isEmpty
    }

    /// The bar once something is listed that can be selected, or something is selected from an earlier search.
    static func offersItsBar(_ search: FileSearchLibrary) -> Bool {
        let files = search.results?.files ?? []
        return !search.selection.rows(showing: files, recommended: search.recommendedURLs).selectable.isEmpty
            || !search.selectedURLs.isEmpty
    }

    private func files(_ files: [FoundFile], isReadOnly: Bool) -> some View {
        ForEach(files) { file in
            // On macOS 27 the day the file was modified stands in the column other lists give the kind.
            if #available(macOS 27, *) {
                RemovalRow(
                    url: file.url,
                    icon: .file(file.url),
                    detail: nil,
                    kind: "\(file.modificationDate, format: .dateTime.day().month(.abbreviated).year())",
                    warning: Self.warning(for: file),
                    size: file.size,
                    isLeftAlone: file.isLeftAlone,
                    isFirst: file.id == files.first?.id,
                    isChoosable: true,
                    isReadOnly: isReadOnly,
                    selection: search, isSelected: search.isSelected(file.url)
                )
                .tag(file.url)
            } else {
                RemovalRow(
                    url: file.url,
                    icon: .file(file.url),
                    detail: "Modified \(file.modificationDate, format: .sinceNow)",
                    warning: Self.warning(for: file),
                    size: file.size,
                    isLeftAlone: file.isLeftAlone,
                    isFirst: file.id == files.first?.id,
                    isChoosable: true,
                    isReadOnly: isReadOnly,
                    selection: search, isSelected: search.isSelected(file.url)
                )
                .tag(file.url)
            }
        }
        .listRowSeparator(.hidden)
    }

    static func warning(for file: FoundFile) -> String? {
        let lines = [
            file.whyItStays.map { String(localized: $0) },
            file.belongsToAnApp
                ? String(localized: "An app keeps this in its Library folder, and may be using it right now.")
                : nil,
            file.heldBack.map { String(localized: $0.explanation) },
            file.freesLessThanItsLength
                ? String(localized: "Moving this frees less than its size of \(file.length.byteCount): another file shares its storage, or it takes less room on disk than that.")
                : nil,
        ].compactMap(\.self)
        return lines.isEmpty ? nil : lines.joined(separator: "\n\n")
    }

    @ViewBuilder
    private func missingAccess(in results: FileSearchResults) -> some View {
        if results.needsFullDiskAccess {
            if home.fullDiskAccessMayBeMissing {
                Text(Self.mayMissFiles)
            } else {
                Text(verbatim: UnreadableFoldersNotice.rescan)
            }
        }
    }

    /// The page's own words where they say more than that nothing was found.
    static func message(for results: FileSearchResults) -> LocalizedStringResource? {
        if !results.didRun { return "Spotlight Didn’t Answer" }
        if results.isNothingIndexed { return "Not Indexed by Spotlight" }
        guard results.files.isEmpty else { return nil }
        if !results.leftOut.isEmpty { return "All Results Left Out" }
        return results.needsFullDiskAccess ? mayMissFiles : nil
    }

    private var phase: ScanPhase {
        if search.isSearching, search.results?.files.isEmpty ?? true { return .scanning(.spotlight) }
        // A first search stopped before it answered says so; one left behind by words since cleared does not.
        if search.results == nil, search.scanRun.wasStopped, search.criteria.isSearchable { return .stopped }
        if search.results == nil { return .message }
        if search.results?.files.isEmpty == true { return .message }
        return .content
    }
}

struct LeftOutLines: View {
    let leftOut: [FileSearch.LeftOut: Int]
    var syncedBy: [SyncKeeper] = []
    var alignment = HorizontalAlignment.center

    var body: some View {
        VStack(alignment: alignment, spacing: 6) {
            ForEach(FileSearch.LeftOut.allCases.filter { leftOut[$0] != nil }, id: \.self) { reason in
                line(for: reason, count: leftOut[reason] ?? 0)
                if reason == .syncs {
                    ForEach(syncedBy, id: \.self) { keeper in
                        if case .app(let app, let marker) = keeper {
                            Text("\(app.name) syncs some of them to your other devices (its marker is \(marker.abbreviatedPath)).")
                                .barInSkeleton()
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func line(for reason: FileSearch.LeftOut, count: Int) -> some View {
        let title = Self.title(for: reason, count: count)
        if let note = Self.note(for: reason) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(title)
                    .barInSkeleton()
                InfoNote(about: Text(title), detail: Text(note), isAlbum: false)
            }
        } else {
            Text(title)
                .barInSkeleton()
        }
    }

    static func title(for reason: FileSearch.LeftOut, count: Int) -> LocalizedStringResource {
        switch reason {
        case .syncs:
            "Left out: ^[\(count) file](inflect: true) in a place that syncs to your other devices"
        case .excluded:
            "Left out: ^[\(count) file](inflect: true) among what you excluded in Settings."
        case .exclusionsNotKnown:
            "Left out: ^[\(count) file](inflect: true) until Peel can read your exclusions."
        case .protected:
            "Left out: ^[\(count) file](inflect: true) in places Peel never moves from"
        case .couldNotBeRead:
            "Left out: ^[\(count) file](inflect: true) macOS didn’t let Peel look at."
        }
    }

    /// What more there is to know about a line, in the circled i beside it, or nil.
    static func note(for reason: FileSearch.LeftOut) -> LocalizedStringResource? {
        switch reason {
        case .syncs: "Peel never moves what syncs, since moving it to the Trash would also remove it from your other devices."
        case .protected: "Such as macOS itself, Mail, Messages, or a photo library."
        case .excluded, .exclusionsNotKnown, .couldNotBeRead: nil
        }
    }
}

struct OutsideTheSearchLine: View {
    let count: Int
    let isKept: Bool
    let keep: () -> Void
    let deselect: () -> Void

    var body: some View {
        HStack {
            if isKept {
                Label("Still selected from earlier searches: ^[\(count) file](inflect: true).", systemImage: "checklist")
                    .labelStyle(.inline)
                    .foregroundStyle(.secondary)
            } else {
                Label("Selected but not in this search: ^[\(count) file](inflect: true).", systemImage: "checklist")
                    .labelStyle(.inline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if !isKept {
                Button("Keep Selected", action: keep)
                    .buttonStyle(.borderless)
            }
            Button("Deselect", action: deselect)
                .buttonStyle(.borderless)
        }
    }
}

private struct FileSearchNote: View {
    enum Kind {
        case limit
        case leftOut([FileSearch.LeftOut: Int], syncedBy: [SyncKeeper])
        case notIndexed([String])
        case stale([String])
    }

    let kind: Kind

    private var symbol: String {
        switch kind {
        case .limit: "exclamationmark.magnifyingglass"
        case .leftOut: "eye.slash"
        case .notIndexed, .stale: "magnifyingglass"
        }
    }

    var body: some View {
        Label {
            switch kind {
            case .limit:
                Text(verbatim: FileSearchList.capWords)
                    .barInSkeleton()
            case .leftOut(let leftOut, let syncedBy):
                LeftOutLines(leftOut: leftOut, syncedBy: syncedBy, alignment: .leading)
            case .notIndexed(let disks):
                Text("Spotlight isn’t indexing \(disks.formatted(.list(type: .and))), so File Search can’t find anything there.")
                    .barInSkeleton()
            case .stale(let disks):
                Text("Spotlight has stopped updating its index of \(disks.formatted(.list(type: .and))), as it does when a disk is full, so files added or changed since may be missing here.")
                    .barInSkeleton()
            }
        } icon: {
            Image(systemName: symbol)
                .drawnInSkeleton(as: .circle)
        }
        .labelStyle(.inline)
        .foregroundStyle(.secondary)
        .listRowSeparator(.hidden)
    }
}

/// The files a search will list, as a skeleton: the limit and the notes over them where the last search had them, the
/// section of files with its heading and Select at its end, and the files as many as the last search listed.
private enum FileSearchSkeleton {
    /// The shape of the search: its files, whether it said the limit, why it left files out, its notes on the disks
    /// Spotlight does not index, whether it could only be read, the apps that sync what it left out, and whether it
    /// lacked Full Disk Access.
    static func shape(of results: FileSearchResults, isOnlyToRead: Bool) -> [[Int]] {
        guard !results.files.isEmpty else { return [] }
        let reasons = FileSearch.LeftOut.allCases
        return [
            results.files.map { row(note: FileSearchList.warning(for: $0) != nil, isLeftAlone: $0.isLeftAlone) },
            results.isTruncated ? [1] : [],
            reasons.indices.compactMap { index in results.leftOut[reasons[index]].map { index | $0 << 3 } },
            [(notIndexed, results.unindexedDisks), (stale, results.staleDisks)].compactMap { note, disks in
                disks.isEmpty ? nil : note | SkeletonNames.kept(disks) << 2
            },
            isOnlyToRead ? [1] : [],
            results.syncedBy.compactMap { keeper in
                guard case .app(let app, let marker) = keeper else { return nil }
                return (SyncApp.allCases.firstIndex(of: app) ?? 0)
                    | SkeletonNames.letters(asWideAs: marker.abbreviatedPath) << 3
            },
            ClosedPlacesNotice.shape(needsFullDiskAccess: results.needsFullDiskAccess, staysClosed: false),
        ]
    }

    private static let notIndexed = 1
    private static let stale = 2

    private static var syncedBy: [SyncKeeper] {
        SkeletonShapes.part(5, of: .fileSearch, fresh: []).compactMap { row in
            guard SyncApp.allCases.indices.contains(row.kind & 7) else { return nil }
            let marker = URL(filePath: "/" + SkeletonNames.name(of: row.kind >> 3))
            return .app(SyncApp.allCases[row.kind & 7], marker: marker)
        }
    }

    /// The kind of the row of a file. On macOS 26 every row has a note, which tells the day its file was modified.
    private static func row(note: Bool = false, isLeftAlone: Bool = false) -> Int {
        let badge: RemovalRow.BadgeKind? = isLeftAlone ? .leftAlone : nil
        return if #available(macOS 27, *) {
            SkeletonRemovalRow.kind(fileIcon: true, note: note, badge: badge)
        } else {
            SkeletonRemovalRow.kind(fileIcon: true, note: true, badge: badge)
        }
    }

    private static var files: [SkeletonRow] {
        SkeletonShapes.part(0, of: .fileSearch, fresh: Array(repeating: row(), count: 12))
    }

    private static var limits: Bool { !SkeletonShapes.part(1, of: .fileSearch, fresh: []).isEmpty }
    private static var readsOnly: Bool { !SkeletonShapes.part(4, of: .fileSearch, fresh: []).isEmpty }

    /// Whether the last search found something to select.
    static var hasItsBar: Bool { !files.isEmpty && !readsOnly }

    /// The limit over the list, where the last search said it.
    struct Limit: View {
        var body: some View {
            if FileSearchSkeleton.limits {
                FileSearchNote(kind: .limit)
                    .beginsSkeleton()
            }
        }
    }

    struct Rows: View {
        var body: some View {
            // Why, and how many, since the words follow the number.
            let leftOut = SkeletonShapes.part(2, of: .fileSearch, fresh: []).filter {
                FileSearch.LeftOut.allCases.indices.contains($0.kind & 7)
            }
            let disks = SkeletonShapes.part(3, of: .fileSearch, fresh: [])
            let access = ClosedPlacesNotice(shape: SkeletonShapes.part(6, of: .fileSearch, fresh: []))
            let limits = FileSearchSkeleton.limits
            let hasBegun = limits || access != nil
            let readsOnly = FileSearchSkeleton.readsOnly
            if let access {
                access.beginsSkeleton(!limits)
            }
            if !leftOut.isEmpty {
                let counts = leftOut.map { (FileSearch.LeftOut.allCases[$0.kind & 7], $0.kind >> 3) }
                FileSearchNote(kind: .leftOut(Dictionary(counts) { first, _ in first }, syncedBy: syncedBy))
                    .beginsSkeleton(!hasBegun)
            }
            ForEach(disks) { note in
                let names = SkeletonNames.of(note.kind >> 2)
                FileSearchNote(kind: note.kind & 3 == notIndexed ? .notIndexed(names) : .stale(names))
                    .beginsSkeleton(!hasBegun && leftOut.isEmpty && note.index == 0)
            }
            Section {
                ForEach(FileSearchSkeleton.files) { row in
                    // On macOS 27 the day a file was modified stands in the column of its kind.
                    if #available(macOS 27, *) {
                        SkeletonRemovalRow(
                            row: row, isFirst: row.index == 0, hasNoteColumn: true, isReadOnly: readsOnly
                        )
                    } else {
                        SkeletonRemovalRow(
                            row: row, isFirst: row.index == 0, hasKind: false, hasNoteColumn: true,
                            isReadOnly: readsOnly
                        )
                    }
                }
                .listRowSeparator(.hidden)
            } header: {
                SectionHeaderLine {
                    SkeletonText(String(localized: readsOnly ? "Found on This Mac" : "Files"))
                } actions: {
                    if !readsOnly {
                        SkeletonSelectMenu()
                    }
                }
                .beginsSkeleton(!hasBegun && leftOut.isEmpty && disks.isEmpty)
            }
        }
    }
}
