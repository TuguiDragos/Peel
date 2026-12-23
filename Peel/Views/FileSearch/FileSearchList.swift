import PeelCore
import SwiftUI

/// The files a search found, and every state of the search, in the list column.
struct FileSearchList: View {
    @Environment(SelectionCarrier.self) private var carrier
    @Environment(FileSearchLibrary.self) private var search
    @Environment(ExclusionsStore.self) private var exclusions
    @State private var isShowingFilters = false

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
                    Label(Self.capWords, systemImage: "exclamationmark.magnifyingglass")
                        .labelStyle(.inline)
                        .foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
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
                if let results = search.results, !results.files.isEmpty, !results.leftOut.isEmpty {
                    Label {
                        LeftOutLines(leftOut: results.leftOut, syncedBy: results.syncedBy, alignment: .leading)
                    } icon: {
                        Image(systemName: "eye.slash")
                    }
                    .labelStyle(.inline)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
                }
                if let results = search.results, !results.files.isEmpty, !results.unindexedDisks.isEmpty {
                    Label(
                        "Spotlight isn’t indexing \(results.unindexedDisks.formatted(.list(type: .and))), so File Search can’t find anything there.",
                        systemImage: "magnifyingglass"
                    )
                    .labelStyle(.inline)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
                }
                if let results = search.results, !results.files.isEmpty, !results.staleDisks.isEmpty {
                    Label(
                        "Spotlight has stopped updating its index of \(results.staleDisks.formatted(.list(type: .and))), as it does when a disk is full, so files added or changed since may be missing here.",
                        systemImage: "magnifyingglass"
                    )
                    .labelStyle(.inline)
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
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
                            if !results.unindexedDisks.isEmpty {
                                Text("Spotlight isn’t indexing \(disks), so File Search can’t find anything there.")
                            }
                        }
                    }
                } else {
                    // A search shows this only once it answered for the criteria as they are now.
                    let criteria = search.criteria
                    ContentUnavailableView {
                        Label("No Results", systemImage: "magnifyingglass")
                    } description: {
                        VStack(spacing: 8) {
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
                        if criteria.narrowingFilters > 0 {
                            Button("Clear Filters") { search.criteria = criteria.clearingFilters() }
                        }
                    }
                }
            }
        } skeleton: {
            SkeletonList {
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
                let isOnlyToRead = Self.isOnlyToRead(list, files: results.files)
                return FileSearchSkeleton.shape(of: results) + [isOnlyToRead ? [1] : []]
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
            couldNotLook: message,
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
                    warning: warning(for: file),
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
                    warning: warning(for: file),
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

    private func warning(for file: FoundFile) -> String? {
        let lines = [
            file.isOnAReadOnlyDisk
                ? String(localized: "This disk cannot be changed, so nothing on it can be moved.")
                : file.requiresPrivileges
                ? String(localized: "File Search moves only what your account can move. Use Finder for this one.")
                : nil,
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

    /// The title of the page's own message where it says more than that nothing was found.
    private var message: LocalizedStringResource? {
        guard let results = search.results else { return nil }
        if !results.didRun { return "Spotlight Didn’t Answer" }
        if results.isNothingIndexed { return "Not Indexed by Spotlight" }
        return results.files.isEmpty && !results.leftOut.isEmpty ? "All Results Left Out" : nil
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
                InfoNote(about: Text(title), detail: Text(note), isAlbum: false)
            }
        } else {
            Text(title)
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

/// The files a search will list, as a skeleton: the limit and the notes over them where the last search had them, the
/// section of files with its heading and Select at its end, and the files as many as the last search listed.
private enum FileSearchSkeleton {
    /// The search's shape: how many files it listed, whether it said the limit, and how many lines each of its notes
    /// over the files had.
    static func shape(of results: FileSearchResults) -> [[Int]] {
        guard !results.files.isEmpty else { return [[], [], []] }
        let leftOut = results.leftOut.isEmpty ? [] : [results.leftOut.count + results.syncedBy.count]
        let disks = (results.unindexedDisks.isEmpty ? [] : [1]) + (results.staleDisks.isEmpty ? [] : [1])
        return [SkeletonShapes.counted([results.files.count])[0], results.isTruncated ? [1] : [], leftOut + disks]
    }

    private static var limits: Bool { !SkeletonShapes.part(1, of: .fileSearch, fresh: []).isEmpty }

    /// Whether the last search found something to select.
    static var hasItsBar: Bool {
        !SkeletonShapes.part(0, of: .fileSearch, fresh: [0]).isEmpty
            && SkeletonShapes.part(3, of: .fileSearch, fresh: []).isEmpty
    }

    /// The limit over the list, where the last search said it.
    struct Limit: View {
        var body: some View {
            if FileSearchSkeleton.limits {
                Note(lines: 1)
                    .beginsSkeleton()
            }
        }
    }

    struct Rows: View {
        var body: some View {
            let notes = SkeletonShapes.part(2, of: .fileSearch, fresh: [])
            let limits = FileSearchSkeleton.limits
            ForEach(notes) { note in
                Note(lines: note.kind)
                    .beginsSkeleton(!limits && note.id == 0)
            }
            Section {
                ForEach(SkeletonShapes.part(0, of: .fileSearch, fresh: Array(repeating: 0, count: 12))) { row in
                    // On macOS 27 the day a file was modified stands in the kind's column, on 26 under its path.
                    if #available(macOS 27, *) {
                        SkeletonRemovalRow(row: row, isFirst: row.id == 0, hasNoteColumn: true)
                    } else {
                        SkeletonRemovalRow(
                            row: row, isFirst: row.id == 0, hasKind: false, hasDetail: true, hasNoteColumn: true
                        )
                    }
                }
                .listRowSeparator(.hidden)
            } header: {
                SectionHeaderLine {
                    SkeletonText(String(localized: "Files"))
                } actions: {
                    SkeletonSelectMenu()
                }
                .beginsSkeleton(!limits && notes.isEmpty)
            }
        }
    }

    /// A note over the files, of as many lines as it had.
    private struct Note: View {
        let lines: Int

        var body: some View {
            Label {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(0..<max(lines, 1), id: \.self) { _ in
                        SkeletonText(String(localized: "Spotlight isn’t indexing \(SkeletonWords.name(0)), so File Search can’t find anything there."))
                    }
                }
            } icon: {
                Image(systemName: "magnifyingglass")
                    .drawnInSkeleton(cornerRadius: .infinity)
            }
            .labelStyle(.inline)
            .listRowSeparator(.hidden)
        }
    }
}
