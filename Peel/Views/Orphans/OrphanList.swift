import PeelCore
import SwiftUI

struct OrphanList: View {
    @Environment(AppLibrary.self) private var library
    @Environment(OrphanLibrary.self) private var orphans
    @Environment(HelperModel.self) private var helper
    @Environment(HomeModel.self) private var home
    @Environment(HomebrewLibrary.self) private var homebrew
    @Environment(SelectionCarrier.self) private var carrier
    @Environment(\.openSettings) private var openSettings
    @State private var searchText = ""
    @State private var notGiven: (name: String, why: FileProblem?)?
    /// The group whose checkbox asks before it selects files Peel recommends none of.
    @State private var askingAbout: OrphanGroup.ID?

    static let nothingYet: LocalizedStringResource = "What removed apps left behind appears here: files named for an app that is not installed, and files of apps Peel saw removed."

    /// Whether the page says that the list of what the person gave to apps and tools can't be read: the groups it
    /// names are then listed again.
    static func saysOwnersCannotBeRead(owners: [String: OrphanOwner]?) -> Bool {
        owners == nil
    }

    static let ownersUnreadable: LocalizedStringResource = "Peel cannot read which app owns these files"
    static let ownersUnreadableNote: LocalizedStringResource =
        "So they are listed here again. Start the list over in Settings > Exclusions."
    static let appsNotKnown: LocalizedStringResource = "Peel cannot tell which apps are installed"
    static let otherAccounts: LocalizedStringResource = "This Mac has other accounts"
    static let otherAccountsNote: LocalizedStringResource =
        "An app one of them keeps in its own Applications folder is not visible from here, so check what you move from /Library."

    fileprivate static var otherAccountsNotice: some View {
        Notice(title: Text(otherAccounts), detail: Text(otherAccountsNote), kind: .note) {}
            .padding(.vertical, 6)
            .listRowSeparator(.hidden)
    }

    static func placesUnread(_ count: Int) -> LocalizedStringResource {
        "It did not read ^[\(count) place](inflect: true) where apps are. Nothing is listed, since the files of an app it cannot see would look orphaned."
    }

    private var ownersUnreadableDetail: String {
        orphans.whyOwnersUnreadable.said(
            after: String(localized: Self.ownersUnreadableNote), about: OrphanOwners.defaultURL
        )
    }

    var body: some View {
        @Bindable var orphans = orphans
        let filtered = filteredGroups
        let forAnAdministrator = filteredForAnAdministrator
        let pages = SelectablePages(filtered.map { ($0.page, $0.selectableRows(canUseHelper: helper.canAct)) })
        let picked = SeeingPages(selection: orphans, pages: pages, hasSeen: carrier.hasSeen, saw: carrier.saw)
        let keepsAMarksPlace = filtered.contains { $0.confidence.tint != nil }
        let asked = askingAbout.flatMap { id in filtered.first { $0.id == id } }
        let askedRows = asked?.selectableRows(canUseHelper: helper.canAct)
            ?? SelectableRows(rows: [], selectable: [], recommended: [])
        let pagePhase = phase(filtered, forAnAdministrator)

        List(selection: $orphans.selection) {
            if Self.saysOwnersCannotBeRead(owners: orphans.owners) {
                OwnersUnreadableNotice(why: ownersUnreadableDetail)
            }
            if orphans.scan?.otherAccountsMayOwn == true {
                Self.otherAccountsNotice
            }
            if let scan = orphans.scan {
                SkippedFolderNotices(
                    crowded: scan.crowdedFolders, cutShort: scan.cutShortLocations.map(\.url), subject: .orphans
                )
                .padding(.vertical, 6)
            }
            if !forAnAdministrator.isEmpty {
                AdministratorRow(items: forAnAdministrator, keepsAMarksPlace: keepsAMarksPlace)
                    .tag(OrphanPage.forAnAdministrator)
                    .listRows()
            }
            ForEach(filtered) { group in
                OrphanGroupRow(
                    group: group, selection: picked, keepsAMarksPlace: keepsAMarksPlace, canUseHelper: helper.canAct,
                    mayNeedFullDiskAccess: home.fullDiskAccessMayBeMissing
                ) { askingAbout = group.id }
                .tag(OrphanPage.group(group.id))
            }
            .listRows()
            if pagePhase == .content, let scan = orphans.scan, Self.opensWithNothingFound(scan) {
                Group {
                    if scan.unreadableLocations.isEmpty {
                        ContentUnavailableView(
                            "No Orphaned Files", systemImage: "checkmark.seal",
                            description: Text("Peel found no orphaned files, but it did not search the places below, which it reaches through a link.")
                        )
                    } else {
                        notEverythingRead(scan.unreadableLocations)
                    }
                }
                .listRowSeparator(.hidden)
            }
            if pagePhase == .content, let places = orphans.scan?.keptElsewhere, !places.isEmpty {
                Section {
                    ForEach(places, id: \.self) { place in
                        NotSearchedOrphanRow(place: place, keepsAMarksPlace: keepsAMarksPlace)
                    }
                    .listRows()
                } header: {
                    Text(NotSearched.heading)
                }
            }
        }
        .accessibilityLabel(Text(Tool.orphans.title))
        .contextMenu(forSelectionType: OrphanPage.self) { pages in
            if pages.count == 1, case .group(let id)? = pages.first,
               let group = filtered.first(where: { $0.id == id }) {
                Button("This Belongs To…") { orphans.groupToGive = group }
            }
        }
        .scanState(
            pagePhase, scan: orphans.scanRun,
            rows: orphans.pages.map { AnyHashable($0) }
        ) {
            if !library.readEverything {
                ContentUnavailableView {
                    Label("Not Every App Could Be Read", systemImage: "exclamationmark.triangle")
                } description: {
                    VStack(spacing: 8) {
                        if library.listOfFoldersUnreadable {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(AppFoldersSection.unreadable)
                                InfoNote(
                                    about: Text(AppFoldersSection.unreadable),
                                    detail: Text(verbatim: library.unreadableListOfFolders(
                                        saying: String(localized: AppFoldersSection.unreadableNote)
                                    )),
                                    isAlbum: false
                                )
                            }
                        }
                        if !library.unreadable.isEmpty {
                            UnreadableFoldersDetail(
                                folders: library.unreadable,
                                needsFullDiskAccess: library.unreadableNeedsFullDiskAccess,
                                saying: Text(Self.placesUnread(library.unreadable.count)),
                                title: Text(Self.appsNotKnown)
                            )
                        }
                    }
                } actions: {
                    EmptyStateActions {
                        if library.listOfFoldersUnreadable {
                            StartOverButton(file: library.foldersFile, startedOver: "Started the list of app folders over.") {
                                library.startFoldersOver()
                            }
                        }
                        UnreadableFoldersActions(
                            folders: library.unreadable,
                            needsFullDiskAccess: library.unreadableNeedsFullDiskAccess
                        )
                    }
                }
            } else if listsNothing, let unreadable = orphans.scan?.unreadableLocations, !unreadable.isEmpty {
                notEverythingRead(unreadable)
            } else if listsNothing {
                ContentUnavailableView(
                    "No Orphaned Files",
                    systemImage: "checkmark.seal",
                    description: Text(Self.nothingYet)
                )
            } else {
                ContentUnavailableView.search(text: searchText)
            }
        } skeleton: {
            OrphanSkeleton(ownersUnreadable: Self.saysOwnersCannotBeRead(owners: orphans.owners))
        }
        .remembersSkeletonShape(of: .orphans) {
            orphans.scan.map { OrphanSkeleton.shape(of: $0, canUseHelper: helper.canAct) }
        }
        .columnSearch(
            text: $searchText, prompt: "Search Orphaned Files",
            when: orphans.scan.map(Self.offersSearch) ?? (isFirstScan && SkeletonShapes.listed(1..<3, of: .orphans))
        )
        .navigationTitle(Text(Tool.orphans.title))
        .announcesScan(
            orphans.isScanning,
            found: orphans.summary(canUseHelper: helper.canAct),
            couldNotLook: !library.readEverything ? "Not Every App Could Be Read"
                : orphans.scan?.unreadableLocations.isEmpty == false ? "Not Everything Could Be Read" : nil,
            wasStopped: orphans.scanRun.wasStopped
        )
        .toolbar {
            ToolbarItem {
                SelectOnEveryPage(pages: pages, selection: orphans, open: nil)
            }
            ToolbarItem {
                RescanButton(
                    isDisabled: !orphans.canScan(library) || orphans.isRemoving,
                    scan: orphans.scanRun
                ) {
                    // What could not be read may be readable now, so the apps are read again first.
                    if !library.readEverything {
                        await library.refresh()
                    }
                    await orphans.refresh(from: library)
                }
            }
        }
        // Scans again when the apps, what could not be read of them, or what Homebrew's casks say of them changes: an
        // older list would call an installed app's files orphaned. It never restarts a first scan the user stopped.
        .task(id: orphans.canScan(library) ? orphans.basis(of: library) : nil) {
            guard orphans.canScan(library), orphans.scannedAgainst != orphans.basis(of: library),
                  !(orphans.scan == nil && orphans.scanRun.wasStopped)
            else { return }
            await orphans.refresh(from: library)
        }
        .rescanOnExclusionChange("OrphanList") { await orphans.refresh(from: library) }
        .rescanAfterPutBack(.orphans) { await orphans.refresh(from: library) }
        // The sheet is this page's: kept in the library, it would open again when the page comes back.
        .onDisappear { orphans.groupToGive = nil }
        .sheet(item: $orphans.groupToGive) { group in
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This Belongs To")
                        .font(.headline)
                    Text(verbatim: group.title)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                AppChooser(apps: library.apps, tools: homebrew.formulae, commands: orphans.offeredCommands) { choice in
                    orphans.groupToGive = nil
                    if case .notSaved(let why) = orphans.give(group, to: choice.owner) { notGiven = (choice.name, why) }
                }
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { orphans.groupToGive = nil }
                        .keyboardShortcut(.cancelAction)
                }
            }
            .frame(width: 410)
            .padding(20)
        }
        .alert(
            "Peel couldn’t save that these files belong to \(notGiven?.name ?? "")",
            isPresented: Binding(get: { notGiven != nil }, set: { if !$0 { notGiven = nil } })
        ) {
            if orphans.owners == nil {
                Button("Open Peel Settings") { SettingsPane.exclusions.open(with: openSettings) }
            }
            Button("OK") {}
                .keyboardShortcut(.defaultAction)
        } message: {
            Text(verbatim: orphans.ownersNotSaved(notGiven?.why))
        }
        .selectAllQuestion(
            Text("Select everything in “\(asked?.title ?? "")”?"),
            notRecommended: Binding(
                get: { asked.map { _ in askedRows.notRecommendedAdded(by: picked.selectedURLs).count } },
                set: { if $0 == nil { askingAbout = nil } }
            ),
            list: askedRows,
            selection: picked,
            removesDownloads: false
        )
    }

    private func phase(_ filtered: [OrphanGroup], _ forAnAdministrator: [AdministratorItem]) -> ScanPhase {
        if !library.readEverything { return .message }
        guard let scan = orphans.scan else { return orphans.scanRun.wasStopped ? .stopped : .scanning(.walk) }
        return Self.phase(
            of: scan, searchText: searchText, leavesARow: !filtered.isEmpty || !forAnAdministrator.isEmpty
        )
    }

    /// While the page's first scan runs and hasn't been stopped.
    private var isFirstScan: Bool {
        orphans.scan == nil && !orphans.scanRun.wasStopped
    }

    /// What the page says when it found nothing and could not read `unreadable`, with the folders to show.
    private func notEverythingRead(_ unreadable: [SearchLocation]) -> some View {
        ContentUnavailableView {
            Label("Not Everything Could Be Read", systemImage: "exclamationmark.triangle")
        } description: {
            UnreadableFoldersDetail(
                folders: unreadable.map(\.url),
                needsFullDiskAccess: orphans.scan?.needsFullDiskAccess == true,
                saying: Text("No orphaned files were found, but Peel did not read ^[\(unreadable.count) folder](inflect: true), so there may be some there.")
            )
        } actions: {
            EmptyStateActions {
                UnreadableFoldersActions(
                    folders: unreadable.map(\.url),
                    needsFullDiskAccess: orphans.scan?.needsFullDiskAccess == true
                )
            }
        }
    }

    /// True once a scan found nothing at all to list, before any search, and left out no place it reaches through a
    /// link: the page then names those places rather than saying only that it found nothing.
    static func listsNothing(_ scan: OrphanScan) -> Bool {
        scan.groups.isEmpty && scan.forAnAdministrator.isEmpty && scan.keptElsewhere.isEmpty
    }

    /// True while the page lists rows a search can narrow: groups, or what only an administrator can move.
    static func offersSearch(_ scan: OrphanScan) -> Bool {
        !scan.groups.isEmpty || !scan.forAnAdministrator.isEmpty
    }

    /// True when the list holds only the places a link leaves out, so its first row says the scan found nothing.
    static func opensWithNothingFound(_ scan: OrphanScan) -> Bool {
        !offersSearch(scan) && !scan.keptElsewhere.isEmpty
    }

    /// A message when the scan lists nothing or a search leaves none of its rows, else the list, which alone holds the
    /// places a link leaves out, so none of them stands under a message.
    static func phase(of scan: OrphanScan, searchText: String, leavesARow: Bool) -> ScanPhase {
        if listsNothing(scan) { return .message }
        if offersSearch(scan), !searchText.isEmpty, !leavesARow { return .message }
        return .content
    }

    private var listsNothing: Bool {
        orphans.scan.map(Self.listsNothing) ?? false
    }

    private var filteredGroups: [OrphanGroup] {
        let groups = OrphanGroup.listed(orphans.scan?.groups ?? []) { $0.movable(canUseHelper: helper.canAct) }
        guard !searchText.isEmpty else { return groups }
        return groups.filter {
            SearchText.matches($0.identifier, searchText) || SearchText.matches($0.title, searchText)
        }
    }

    /// What only an administrator can move, all of it while the search names its row, and otherwise the items whose
    /// path or app the search names.
    private var filteredForAnAdministrator: [AdministratorItem] {
        let items = orphans.scan?.forAnAdministrator ?? []
        guard !searchText.isEmpty, !SearchText.matches(String(localized: AdministratorRow.title), searchText) else {
            return items
        }
        return items.filter { item in
            SearchText.matches(item.item.url.path(percentEncoded: false), searchText)
                || item.apps.contains { SearchText.matches($0, searchText) }
        }
    }
}

/// A row of the list: a checkbox, the mark of a group Peel is unsure of, the names and the size. The mark keeps its
/// place on every row while one group listed has it, so every name starts at the same place.
private struct OrphanListRow<Box: View, Mark: View, Names: View, Figure: View>: View {
    let keepsAMarksPlace: Bool
    @ViewBuilder let box: Box
    @ViewBuilder let mark: Mark
    @ViewBuilder let names: Names
    @ViewBuilder let figure: Figure

    var body: some View {
        MarkBeforeLines(spacing: 5) {
            box
        } lines: {
            MarksAfterLines(spacing: 10) {
                HStack(spacing: 6) {
                    if keepsAMarksPlace {
                        MarkBeforeLines(spacing: 5) { mark } lines: { names }
                    } else {
                        names
                    }
                    Spacer(minLength: 6)
                }
            } marks: {
                figure
            }
        }
        .padding(.vertical, 2)
    }
}

/// The row of what only an administrator can move, first in the list. It has no checkbox, since only an
/// administrator can move these, in Finder; its title starts where the groups' names do.
private struct AdministratorRow: View {
    static let title: LocalizedStringResource = "Needs an Administrator"
    let items: [AdministratorItem]
    let keepsAMarksPlace: Bool

    var body: some View {
        OrphanListRow(keepsAMarksPlace: keepsAMarksPlace) {
            NativeCheckbox(isOn: .constant(false), label: "")
                .hidden()
                .accessibilityHidden(true)
        } mark: {
            Image(systemName: "exclamationmark.triangle")
                .hidden()
                .accessibilityHidden(true)
        } names: {
            Text(Self.title)
                .lineLimit(1)
        } figure: {
            Text(SizeTotal(items.map(\.item.size)).text)
                .rowFigure()
        }
    }
}

/// A place the scan left out because a link leads to it: the link's symbol in place of the checkbox, which says why,
/// the place and its details where the groups' names stand, and the link itself in Finder.
private struct NotSearchedOrphanRow: View {
    let place: LinkedPlace
    let keepsAMarksPlace: Bool

    var body: some View {
        OrphanListRow(keepsAMarksPlace: keepsAMarksPlace) {
            ExplainingCheckbox(
                isOn: .constant(false), label: place.spelled.abbreviatedPath, whyNot: NotSearched.whyNot(place)
            )
        } mark: {
            Image(systemName: "exclamationmark.triangle")
                .hidden()
                .accessibilityHidden(true)
        } names: {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: place.spelled.abbreviatedPath)
                    .lineLimit(1)
                    .truncationMode(.middle)
                NotSearched.Details(place: place)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // The symbol in place of the checkbox already says all of it.
            .accessibilityHidden(true)
        } figure: {
            ShowInFinderButton(url: place.link)
        }
    }
}

struct OrphanGroupRow: View {
    let group: OrphanGroup
    /// Every group listed, so a click counts this group's page as seen, and the bar counts what it selected.
    let selection: any RowSelection
    let keepsAMarksPlace: Bool
    let canUseHelper: Bool
    var mayNeedFullDiskAccess = false
    /// Asks before a click selects the files of a group Peel recommends none of.
    let ask: () -> Void

    var body: some View {
        let rows = group.selectableRows(canUseHelper: canUseHelper)
        let chosen = rows.groupSelection(in: selection.selectedURLs)
        OrphanListRow(keepsAMarksPlace: keepsAMarksPlace) {
            ExplainingCheckbox(
                // A click follows the group's rule, whatever state AppKit moved the box to.
                isOn: Binding(
                    get: { chosen == .all },
                    set: { _ in
                        let selected = selection.selectedURLs
                        if rows.asksBeforeClickingGroup(in: selected) {
                            ask()
                        } else {
                            selection.select(rows.clickingGroup(in: selected))
                        }
                    }
                ),
                label: group.title,
                isMixed: chosen == .some,
                whyNot: rows.selectable.isEmpty
                    ? Self.whyNothingCanBeSelected(in: group, mayNeedFullDiskAccess: mayNeedFullDiskAccess) : nil
            )
        } mark: {
            if group.confidence.tint != nil {
                Image(systemName: "exclamationmark.triangle")
                    .rowTint(.orange)
                    .help(group.confidence.summary)
                    .accessibilityLabel(group.confidence.summary)
            } else {
                Image(systemName: "exclamationmark.triangle")
                    .hidden()
                    .accessibilityHidden(true)
            }
        } names: {
            OrphanNamesLayout {
                // The checkbox beside it already says the name.
                Text(verbatim: group.title)
                    .accessibilityHidden(true)
            } identifier: {
                if group.rememberedApp != nil {
                    Text(verbatim: group.identifier)
                }
            }
        } figure: {
            if let figure = group.figure(canUseHelper: canUseHelper) {
                Text(figure.text)
                    .rowFigure()
            }
        }
    }

    /// Why nothing in a group can be selected, with the symbol that stands in place of its checkbox: Peel leaves every
    /// file alone, or they need the helper.
    static func whyNothingCanBeSelected(
        in group: OrphanGroup, mayNeedFullDiskAccess: Bool = false
    ) -> ExplainingCheckbox.WhyNot {
        if let leftAlone = OrphanDetailView.whyNothingMoves(in: group, mayNeedFullDiskAccess: mayNeedFullDiskAccess) {
            return ExplainingCheckbox.WhyNot(
                heading: group.title, detail: leftAlone, symbol: "hand.raised", headingIsAName: true
            )
        }
        let detail = group.items.count == 1
            ? String(localized: "It needs administrator access, which the Peel helper provides. Settings > Helper says what the helper needs.")
            : String(localized: "They need administrator access, which the Peel helper provides. Settings > Helper says what the helper needs.")
        return ExplainingCheckbox.WhyNot(
            heading: group.title, detail: detail, symbol: "lock.fill", headingIsAName: true
        )
    }
}

/// How a group's names are laid out in its row, for a group and for its skeleton alike: its title and, when Peel
/// remembers the app it was found for, that app's identifier under it.
private struct OrphanNamesLayout<Title: View, Identifier: View>: View {
    @ViewBuilder let title: Title
    @ViewBuilder let identifier: Identifier

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            title
                .lineLimit(1)
                .truncationMode(.middle)
            identifier
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

private struct OwnersUnreadableNotice: View {
    @Environment(\.openSettings) private var openSettings
    let why: String

    var body: some View {
        Notice(title: Text(OrphanList.ownersUnreadable), detail: Text(verbatim: why)) {
            Button("Open Peel Settings") { SettingsPane.exclusions.open(with: openSettings) }
        }
        .padding(.vertical, 6)
        .listRowSeparator(.hidden)
    }
}

/// Orphaned Files while its first scan runs: the note about the Mac's other accounts and the row of what needs an
/// administrator where they showed last time, then the groups, each with its mark, second line and figure where it
/// had them.
private struct OrphanSkeleton: View {
    private static let hasSecondLine = 1
    private static let hasMark = 2
    private static let hasFigure = 4
    /// Whether the list of who owns what can't be read, which Peel knows before the scan.
    let ownersUnreadable: Bool

    var body: some View {
        let notes = SkeletonShapes.part(0, of: .orphans, fresh: [])
        let administrator = SkeletonShapes.part(1, of: .orphans, fresh: [])
        let groups = SkeletonShapes.part(2, of: .orphans, fresh: Array(repeating: Self.hasFigure, count: 14))
        let skipped = SkeletonShapes.part(3, of: .orphans, fresh: [])
        let keepsAMarksPlace = groups.contains { $0.kind & Self.hasMark != 0 }
        SkeletonList {
            if ownersUnreadable {
                OwnersUnreadableNotice(why: "")
            }
            if !notes.isEmpty {
                OrphanList.otherAccountsNotice
            }
            SkeletonNotices(rows: skipped)
                .padding(.vertical, 6)
            if !administrator.isEmpty {
                OrphanListRow(keepsAMarksPlace: keepsAMarksPlace) {
                    NativeCheckbox(isOn: .constant(false), label: "")
                        .hidden()
                } mark: {
                    Image(systemName: "exclamationmark.triangle")
                        .hidden()
                } names: {
                    Text(AdministratorRow.title)
                        .barInSkeleton()
                        .lineLimit(1)
                } figure: {
                    SkeletonText(SkeletonWords.size(0))
                        .rowFigure()
                }
                .listRows()
            }
            ForEach(groups) { row in
                OrphanListRow(keepsAMarksPlace: keepsAMarksPlace) {
                    ExplainingCheckbox(isOn: .constant(false), label: "")
                } mark: {
                    Image(systemName: "exclamationmark.triangle")
                        .drawnInSkeleton(cornerRadius: 3)
                        .opacity(row.kind & Self.hasMark == 0 ? 0 : 1)
                } names: {
                    OrphanNamesLayout {
                        SkeletonText(SkeletonWords.identifier(row.index))
                    } identifier: {
                        if row.kind & Self.hasSecondLine != 0 {
                            SkeletonText(SkeletonWords.identifier(row.index + 7))
                        }
                    }
                } figure: {
                    if row.kind & Self.hasFigure != 0 {
                        SkeletonText(SkeletonWords.size(row.index))
                            .rowFigure()
                    }
                }
            }
            .listRows()
            NotSearchedSkeleton(places: SkeletonShapes.part(4, of: .orphans, fresh: [])) {
                OrphanListRow(keepsAMarksPlace: keepsAMarksPlace) {
                    ExplainingCheckbox(isOn: .constant(false), label: "")
                } mark: {
                    Image(systemName: "exclamationmark.triangle")
                        .hidden()
                } names: {
                    VStack(alignment: .leading, spacing: 1) {
                        NotSearched.SkeletonName()
                        NotSearched.SkeletonDetails()
                            .font(.caption)
                    }
                } figure: {
                    ShowInFinderButton(url: SkeletonWords.folder)
                }
            }
        }
    }

    /// The shape of the page: a part for each section, in their order, and for each group what its row shows. With
    /// nothing found it has none, since a message then stands over the places the scan did not search.
    static func shape(of scan: OrphanScan, canUseHelper: Bool) -> [[Int]] {
        guard !OrphanList.opensWithNothingFound(scan) else { return [] }
        let groups = OrphanGroup.listed(scan.groups) { $0.movable(canUseHelper: canUseHelper) }
        return [
            scan.otherAccountsMayOwn ? [0] : [],
            scan.forAnAdministrator.isEmpty ? [] : [0],
            groups.map { group in
                (group.rememberedApp == nil ? 0 : hasSecondLine) | (group.confidence.tint == nil ? 0 : hasMark)
                    | (group.figure(canUseHelper: canUseHelper) == nil ? 0 : hasFigure)
            },
            SkeletonNotice.kinds(
                unread: [], needsFullDiskAccess: false, crowded: scan.crowdedFolders.count,
                cutShort: scan.cutShortLocations.count
            ),
            Array(repeating: 0, count: scan.keptElsewhere.count),
        ]
    }
}
