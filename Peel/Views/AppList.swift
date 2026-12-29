import PeelCore
import PeelLink
import SwiftUI

struct AppList: View {
    @Environment(AppLibrary.self) private var library
    @Environment(ExclusionsStore.self) private var exclusions
    @Environment(\.openSettings) private var openSettings
    let searchText: String

    var body: some View {
        @Bindable var library = library
        let visible = library.visibleApps(matching: searchText)
        let excluded = library.excludedIDs(by: exclusions.exclusions)
        let row = { (app: InstalledApp) in self.row(for: app, isExcluded: excluded.contains(app.id)) }
        let noticesAbove = library.teamRecordProblem != nil || library.listOfFoldersUnreadable
            || !library.foldersLeftOut.isEmpty || !library.unreadable.isEmpty
        let unreadInstead = Self.saysWhatItDidNotReadInsteadOfTheList(
            listsApps: !library.apps.isEmpty, unreadable: library.unreadable
        )

        ScrollViewReader { scroll in
            List(selection: $library.selection) {
                ForEach(AppListNotice.shown(library), id: \.self) { AppListNotice(kind: $0) }
                if !unreadInstead {
                    UnreadableFoldersNotice(
                        folders: library.unreadable, needsFullDiskAccess: library.unreadableNeedsFullDiskAccess
                    )
                }
                if visible.waiting.isEmpty {
                    ForEach(visible.rest, content: row)
                        .listRows()
                } else {
                    Section {
                        SectionRows(data: visible.waiting, opensTheList: !noticesAbove, row: row)
                    } header: {
                        Text("Updates Available")
                    }
                    if !visible.rest.isEmpty {
                        Section {
                            ForEach(visible.rest, content: row)
                                .listRows()
                        } header: {
                            Text("Everything Else")
                        }
                    }
                }
            }
            .accessibilityLabel(Text(Tool.applications.title))
            .onSpace { library.toggleChosen(in: visible.ids) }
            .onKeyPress(keys: [.upArrow, .downArrow], phases: .down) { key in
                let step = key.key == .downArrow ? 1 : -1
                guard let app = library.goOn(by: step, in: visible.ids) else { return .ignored }
                scroll.scrollTo(app)
                return .handled
            }
        }
        .scrollBarBelowSectionHeaders(!library.apps.isEmpty)
        .overlay {
            if visible.isEmpty, !library.apps.isEmpty, !searchText.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else if visible.isEmpty, !library.apps.isEmpty {
                ContentUnavailableView(
                    "No Apps Match",
                    systemImage: "line.3.horizontal.decrease.circle",
                    description: Text("Change the filters to see more apps.")
                )
            } else if library.hasLoaded, !library.isLoading, unreadInstead {
                ContentUnavailableView {
                    Label("Not Everything Could Be Read", systemImage: "exclamationmark.triangle")
                } description: {
                    UnreadableFoldersDetail(
                        folders: library.unreadable, needsFullDiskAccess: library.unreadableNeedsFullDiskAccess
                    )
                } actions: {
                    EmptyStateActions {
                        UnreadableFoldersActions(
                            folders: library.unreadable, needsFullDiskAccess: library.unreadableNeedsFullDiskAccess
                        )
                    }
                }
            } else if library.hasLoaded, !library.isLoading, library.apps.isEmpty {
                ContentUnavailableView(
                    "No Apps Found",
                    systemImage: "app.dashed",
                    description: Text("Peel found no apps in the Applications folders, which on a Mac in use means it couldn’t read them.")
                )
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let applicationURLs = urls.compactMap(OpenRequest.applicationURL(from:))
            guard !applicationURLs.isEmpty else { return false }
            Task { await library.revealRequested(applicationURLs) }
            return true
        }
        .scanState(
            library.isLoading && library.apps.isEmpty ? .scanning(.walk) : .content,
            scan: library.scanRun, rows: library.apps.map { AnyHashable($0.id) }
        ) {
            EmptyView()
        } skeleton: {
            AppListSkeleton()
        }
        .rowsAtLeast(48)
        .remembersSkeletonShape(of: .applications) { library.hasLoaded && !library.isLoading ? skeletonShape : nil }
        .navigationTitle(Text(Tool.applications.title))
        .announcesScan(
            library.isReadingAsAsked,
            found: library.summary,
            couldNotLook: unreadInstead ? "Not Everything Could Be Read" : nil,
            wasStopped: library.scanRun.wasStopped
        )
        .announcesScan(
            library.isCheckingEveryApp,
            found: Tool.applications.sentence(for: Looked(count: library.appsWithUpdates.count, size: nil)),
            wasStopped: !library.showsUpdates
        )
        .toolbar {
            ToolbarItem {
                ExportMenu()
            }
            ToolbarItem {
                AppListMenu()
            }
            ToolbarItem {
                RescanButton(isDisabled: library.isLoading, scan: library) {
                    await library.rescan()
                }
            }
        }
        .task(id: library.revision) {
            await library.loadSizes()
        }
    }

    /// The page's shape: the apps waiting for an update, then the rest, each whether its row has a line under its name,
    /// and the notices over them.
    private var skeletonShape: [[Int]] {
        let visible = library.visibleApps(matching: "")
        let unreadInstead = Self.saysWhatItDidNotReadInsteadOfTheList(
            listsApps: !library.apps.isEmpty, unreadable: library.unreadable
        )
        let kind = { (app: InstalledApp) in
            AppRow.hasCaption(
                app, sort: library.sort, hasUpdate: library.hasUpdate(app), updateStatus: library.updateStatuses[app.id]
            ) ? 1 : 0
        }
        let unread = SkeletonNotice.kinds(
            unread: unreadInstead ? [] : library.unreadable, needsFullDiskAccess: library.unreadableNeedsFullDiskAccess
        )
        return [
            visible.waiting.map(kind), visible.rest.map(kind), AppListNotice.shown(library).map(\.rawValue), unread,
        ]
    }

    /// Whether the page says in place of its list which folders Peel did not read: when it lists no app and some were
    /// not read, which is then the likely reason. The note above the list names them only while it lists apps.
    static func saysWhatItDidNotReadInsteadOfTheList(listsApps: Bool, unreadable: [URL]) -> Bool {
        !listsApps && !unreadable.isEmpty
    }

    private func row(for app: InstalledApp, isExcluded: Bool) -> some View {
        AppRow(
            library: library,
            app: app,
            updateStatus: library.updateStatuses[app.id],
            size: library.sizes[app.id],
            isUnmeasured: library.unmeasured.contains(app.id),
            sharesStorage: library.sharingStorage.contains(app.id),
            teamChange: app.bundleIdentifier.flatMap { library.teamChanges[$0] },
            sort: library.sort,
            hasUpdate: library.hasUpdate(app),
            isPicked: library.picked.contains(app.id),
            canBePicked: !library.neverMoved.contains(app.id),
            isExcluded: isExcluded
        )
        .tag(app.id)
        .contextMenu {
            ItemMenu(url: app.url, appIdentifier: app.bundleIdentifier, isExcluded: isExcluded)
        }
    }
}

private struct AppListNotice: View {
    enum Kind: Int {
        case teamRecordUnreadable, teamRecordUnsaved, foldersUnreadable, foldersLeftOut
    }

    @Environment(AppLibrary.self) private var library
    @Environment(\.openSettings) private var openSettings
    let kind: Kind

    static func shown(_ library: AppLibrary) -> [Kind] {
        let record: Kind? = switch library.teamRecordProblem {
        case .unreadable?: .teamRecordUnreadable
        case .unsaved?: .teamRecordUnsaved
        case nil: nil
        }
        let folders: [Kind?] = [
            library.listOfFoldersUnreadable ? .foldersUnreadable : nil,
            library.foldersLeftOut.isEmpty ? nil : .foldersLeftOut,
        ]
        return ([record] + folders).compactMap(\.self)
    }

    var body: some View {
        notice
            .padding(.vertical, 6)
            .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private var notice: some View {
        switch kind {
        case .teamRecordUnreadable:
            Notice(
                title: Text("Peel can’t read its record of who signs your apps"),
                detail: Text(verbatim: whyTheRecord(String(localized: "Peel cannot warn you when the signer of an app changes until the record can be read or you start it over. Starting over keeps the old file beside a new one.")))
            ) {
                StartOverButton(file: library.teamRecordFile, startedOver: "Started the record of who signs your apps over.") {
                    await library.startTeamRecordOver()
                }
            }
        case .teamRecordUnsaved:
            Notice(
                title: Text("Peel couldn’t save its record of who signs your apps"),
                detail: Text(verbatim: whyTheRecord(String(localized: "Until it can, Peel may not warn you when an app’s signer changes.")))
            ) {}
        case .foldersUnreadable:
            Notice(
                title: Text("Peel cannot read its list of app folders"),
                detail: Text(verbatim: library.unreadableListOfFolders(saying: String(localized: "Orphaned Files lists nothing until it can. Starting over keeps the old list beside a new one."))),
                kind: .note
            ) {
                StartOverButton(file: library.foldersFile, startedOver: "Started the list of app folders over.") {
                    await library.startFoldersOver()
                }
            }
        case .foldersLeftOut:
            Notice(
                title: Text("Peel no longer looks in some app folders"),
                detail: Text(verbatim: RemovalFailureAlert.firstItems(
                    library.foldersLeftOut.map(\.folder.abbreviatedPath)
                ).joined(separator: "\n")),
                kind: .note
            ) {
                Button("Open Peel Settings") { SettingsPane.general.open(with: openSettings) }
            }
        }
    }

    private func whyTheRecord(_ consequence: String) -> String {
        switch library.teamRecordProblem {
        case .unreadable(let why)?: why.said(after: consequence, about: library.teamRecordFile)
        case .unsaved(let why)?: why.said(after: consequence, about: library.teamRecordFile)
        case nil: ""
        }
    }
}

/// Writes out what is installed and where each app came from.
private struct ExportMenu: View {
    @Environment(AppLibrary.self) private var library
    @Environment(HomebrewLibrary.self) private var homebrew

    var body: some View {
        Menu {
            ExportListMenuContent(library: library, homebrew: homebrew)
        } label: {
            ToolbarMenuLabel(title: "Export List of Apps", systemImage: "doc.badge.arrow.up")
        }
        .disabled(!InventoryExport.canExport(library: library, homebrew: homebrew))
        .help(Text("Save a list of what is installed and where it came from"))
    }
}

private struct AppListMenu: View {
    @Environment(AppLibrary.self) private var library

    var body: some View {
        let filters = library.activeFilters
        Menu {
            AppListMenuContent(library: library)
        } label: {
            ToolbarMenuLabel(title: "Sort and Filter", systemImage: filters > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .accessibilityValue(filters > 0 ? Text("^[\(filters) filter](inflect: true) on") : Text(verbatim: ""))
    }
}

/// How the Applications list is sorted and filtered, shared by its toolbar menu and View > Sort and Filter.
struct AppListMenuContent: View {
    @Bindable var library: AppLibrary

    var body: some View {
        Picker("Sort By", selection: $library.sort) {
            ForEach(AppSort.allCases) { sort in
                Text(sort.title).tag(sort)
            }
        }
        .pickerStyle(.inline)

        Section("Source") {
            ForEach(AppSource.allCases) { source in
                Toggle(String(localized: source.title), isOn: Binding(
                    get: { library.sources.contains(source) },
                    set: { isOn in
                        if isOn {
                            library.sources.insert(source)
                        } else {
                            library.sources.remove(source)
                        }
                    }
                ))
            }
        }

        let developers = library.developers
        if !developers.isEmpty {
            Picker(selection: $library.selectedDeveloper) {
                Text("All Developers").tag(String?.none)
                ForEach(developers, id: \.self) { developer in
                    Text(verbatim: developer).tag(String?.some(developer))
                }
            } label: {
                Text(LocalizedStringResource("Developer (maker)", defaultValue: "Developer", comment: "Who makes an app, as a filter of the app list; not the Developer tool."))
            }
            .pickerStyle(.menu)
        }

        Section {
            Toggle("Not Opened in \(AppLibrary.unusedMonths) Months", isOn: $library.showsOnlyUnused)
        }
    }
}

struct AppRow: View {
    /// Only written to, by the checkbox: everything the row draws is passed in. Observation tracks a whole
    /// stored property, not one key, so a row that read `library.sizes[app.id]` would be redrawn every time any
    /// app's size arrived.
    let library: AppLibrary
    let app: InstalledApp
    let updateStatus: UpdateStatus?
    let size: Int64?
    /// True when the bundle could not be measured, so the size reads "Unknown" rather than staying blank as it does
    /// while it is measured.
    let isUnmeasured: Bool
    /// True when the size is far below the space the app takes, because most of it is shared with another copy.
    let sharesStorage: Bool
    let teamChange: TeamRegistry.Change?
    let sort: AppSort
    let hasUpdate: Bool
    let isPicked: Bool
    /// False for an app no page of Peel's moves: its page says who removes it instead.
    let canBePicked: Bool
    let isExcluded: Bool

    /// Why an app no page of Peel moves can't be picked, its raised hand standing in place of the checkbox.
    static func whyNotPicked(_ name: String) -> ExplainingCheckbox.WhyNot {
        ExplainingCheckbox.WhyNot(
            heading: name,
            detail: String(localized: "Peel does not remove this app with others. Its page says how it is removed."),
            symbol: "hand.raised",
            headingIsAName: true
        )
    }

    /// Whether its row has a line under the app's name.
    static func hasCaption(_ app: InstalledApp, sort: AppSort, hasUpdate: Bool, updateStatus: UpdateStatus?) -> Bool {
        hasUpdate && updateStatus?.displayVersion != nil || AppRowCaption(app: app, sort: sort) != nil
    }

    var body: some View {
        AppRowLayout {
            ExplainingCheckbox(
                isOn: pick, label: app.name,
                help: canBePicked ? String(localized: "Select this app to remove it with others") : nil,
                whyNot: canBePicked ? nil : Self.whyNotPicked(app.name)
            )
        } icon: {
            AppIcon(url: app.url)
        } name: {
            // The checkbox beside it already says the name.
            Text(app.name)
                .accessibilityHidden(true)
        } caption: {
            captionLine
        } marks: {
            if let change = teamChange {
                let words = change.current.isEmpty ? Text("No developer signs it anymore") : Text("Signed by someone else now")
                Image(systemName: "exclamationmark.shield.fill")
                    .rowTint(.orange)
                    .help(words)
                    .accessibilityLabel(words)
            }
            if isExcluded {
                Image(systemName: "hand.raised.fill")
                    .foregroundStyle(.secondary)
                    .help(Text(.excludedApp))
                    .accessibilityLabel(Text(.excludedApp))
            }
            if sharesStorage {
                let words = Text("Most of this app’s files share their space on disk with another copy of it, such as one in the Trash, so moving it frees much less than its size.")
                Image(systemName: "link")
                    .foregroundStyle(.secondary)
                    .help(words)
                    .accessibilityLabel(Text("Shares storage"))
            }
            AppRowSize(words: size?.byteCount ?? (isUnmeasured ? String(localized: "Unknown") : ""))
        }
    }

    /// The versions this row sits between, when it is waiting for an update.
    private var update: (installed: String?, latest: String)? {
        guard hasUpdate, let latest = updateStatus?.displayVersion else { return nil }
        return (app.versionItRuns, latest)
    }

    /// An app waiting for an update says which version it would go to, the way the Homebrew list does. The
    /// section heading already says an update is waiting, so the version is the part worth reading.
    ///
    /// Some versions are long, so the pair "installed → latest" shows only where it fits. Otherwise the latest
    /// version shows alone, cut at the end if need be, keeping its start, where the most significant part is.
    @ViewBuilder
    private var captionLine: some View {
        if let update {
            if let installed = update.installed {
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: "\(installed) → \(update.latest)").monospacedDigit()
                    Text(verbatim: update.latest).monospacedDigit()
                }
                // The arrow is drawn, not spoken.
                .accessibilityLabel(Text("Update available: \(update.latest)"))
            } else {
                Text("Update to \(update.latest)")
            }
        } else if let caption = AppRowCaption(app: app, sort: sort) {
            switch caption {
            case .opened(let lastUsedDate): Text("Opened \(lastUsedDate, format: .sinceNow)")
            case .added(let dateAdded): Text("Added \(dateAdded, format: .sinceNow)")
            case .version(let version): Text(verbatim: version)
            case .neverOpened: Text("Never opened")
            }
        }
    }

    private var pick: Binding<Bool> {
        Binding(get: { isPicked }, set: { library.setPicked($0, app.id) })
    }
}

/// How an app's row is laid out, for an app and for its skeleton alike: its checkbox, icon, name and the line under
/// it, then its marks and its size at the end.
private struct AppRowLayout<Box: View, Icon: View, Name: View, Caption: View, Marks: View>: View {
    @ViewBuilder let box: Box
    @ViewBuilder let icon: Icon
    @ViewBuilder let name: Name
    @ViewBuilder let caption: Caption
    @ViewBuilder let marks: Marks

    var body: some View {
        MarksAfterLines(spacing: 10) {
            HStack(spacing: 10) {
                box
                icon
                    .frame(width: AppIcon.inApplications, height: AppIcon.inApplications)
                VStack(alignment: .leading, spacing: 1) {
                    name
                        .lineLimit(1)
                    caption
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
            }
        } marks: {
            marks
        }
        .padding(.vertical, 2)
    }
}

/// The size at the end of the row of an app, drawn even before it is known, so nothing shifts when it comes.
private struct AppRowSize: View {
    /// As wide as the widest size the list prints, so the marks in front of it line up from row to row.
    private static let least: CGFloat = 56
    let words: String

    var body: some View {
        Text(verbatim: words)
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(minWidth: Self.least, alignment: .trailing)
    }
}

/// Applications while it reads the apps for the first time: the apps waiting for an update, then the rest, as many as
/// last time, each with its line under the name where it had one.
private struct AppListSkeleton: View {
    var body: some View {
        let waiting = SkeletonShapes.part(0, of: .applications, fresh: [])
        let rest = SkeletonShapes.part(1, of: .applications, fresh: Array(repeating: 1, count: 14))
        let notices = SkeletonShapes.part(2, of: .applications, fresh: [])
        let unread = SkeletonShapes.part(3, of: .applications, fresh: [])
        SkeletonList {
            ForEach(notices) { row in
                AppListNotice.Kind(rawValue: row.kind).map(AppListNotice.init)
            }
            SkeletonNotices(rows: unread)
            if waiting.isEmpty {
                ForEach(rest, content: row)
                    .listRows()
            } else {
                Section {
                    SectionRows(data: waiting, opensTheList: notices.isEmpty && unread.isEmpty, row: row)
                } header: {
                    SkeletonText(String(localized: "Updates Available"))
                }
                if !rest.isEmpty {
                    Section {
                        ForEach(rest, content: row)
                            .listRows()
                    } header: {
                        SkeletonText(String(localized: "Everything Else"))
                    }
                }
            }
        }
        .scrollBarBelowSectionHeaders(true)
    }

    private func row(_ row: SkeletonRow) -> some View {
        AppRowLayout {
            ExplainingCheckbox(isOn: .constant(false), label: "")
        } icon: {
            SkeletonIcon(size: AppIcon.inApplications)
        } name: {
            SkeletonText(SkeletonWords.name(row.index))
        } caption: {
            if row.kind == 1 {
                SkeletonText(SkeletonWords.detail(row.index))
            }
        } marks: {
            // The apps are measured once they are listed, so no figure waits here.
            AppRowSize(words: "")
        }
    }
}
