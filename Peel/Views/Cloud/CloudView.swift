import Accessibility
import AppKit
import PeelCore
import SwiftUI

/// The iCloud Drive page, which frees the local copies of files that are safely in iCloud. Nothing here goes to
/// the Trash or into History: each file stays in iCloud and downloads again when it is opened.
struct CloudView: View {
    @Environment(CloudLibrary.self) private var cloud
    @Environment(HomeModel.self) private var home
    @State private var isConfirming = false
    @State private var freed: BarNotice?
    /// What the last Remove Downloads left as it was, which an alert tells, since the list moves on without it.
    @State private var leftAlone: LeftAlone?
    @State private var searchText = ""
    /// Opened while browsing; during a search every folder with a match is open unless closed.
    @State private var opened: Set<URL> = []
    @State private var closedInSearch: Set<URL> = []
    /// The folder whose checkbox asks before it selects downloads Peel recommends none of.
    @State private var askingAbout: CloudFolder.ID?

    var body: some View {
        let listed = cloud.files(matching: searchText)
        let folders = cloud.folders(matching: searchText)
        let asked = askingAbout.flatMap { id in folders.first { $0.id == id } }
        let askedRows = (asked?.files ?? []).selectableRows
        CheckboxList(
            rows: folders.flatMap { [$0.url] + (isOpen($0) ? $0.files.map(\.url) : []) },
            press: { press($0, in: folders) }, open: { open($0, $1, in: folders) }
        ) {
            header
                .listRowSeparator(.hidden)
            RemovalsHeldBanner(recordsInHistory: false)
            ScanResults(skeleton: { CloudSkeleton.Rows() }) {
                if Self.saysWhatItDidNotReadAboveTheList(files: cloud.files) {
                    UnreadableFoldersNotice(folders: cloud.notRead)
                    if !whyPartlyRead.isEmpty {
                        Self.partlyReadNotice(partlyReadNote, needsFullDiskAccess: accessHelp == .onceTurnedOn)
                    }
                }

                if !cloud.refusals.isEmpty {
                    Section {
                        let (groups, more) = RemovalFailureAlert.grouped(cloud.refusals, reason: \.explanation)
                        ForEach(groups, id: \.reason) { group in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.items[0].explanation(for: group.items.count))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                ForEach(group.items) { refusal in
                                    Text(refusal.url.abbreviatedPath)
                                        .font(.callout)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                        .listRows()
                        if more > 0 {
                            HStack {
                                Text(verbatim: String(inflecting: "And ^[\(more) more item](inflect: true)."))
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                CopyButton(
                                    text: RemovalFailureAlert.underTheirReasons(
                                        cloud.refusals.map { ($0.url.fullPath, $0.explanation(for:)) }, limit: nil
                                    ).joined(separator: "\n\n"),
                                    title: "Copy Details"
                                )
                            }
                            .listRows()
                        }
                    } header: {
                        heading("Still Here", "These were left as they are, under the reason they stayed.")
                    }
                }

                if !listed.isEmpty {
                    let hasNoteColumn = Self.hasNoteColumn(listed)
                    Section {
                        ForEach(Array(folders.enumerated()), id: \.element.id) { index, folder in
                            let open = isOpen(folder)
                            CloudFolderRow(
                                folder: folder,
                                rows: folder.files.selectableRows,
                                isOpen: open,
                                hasNoteColumn: hasNoteColumn,
                                isFirst: index == 0,
                                selection: cloud,
                                ask: { askingAbout = folder.id },
                                toggleOpen: { toggle(folder) }
                            )
                            if open {
                                ForEach(folder.files) { file in
                                    RemovalRow(
                                        url: file.url,
                                        name: file.name,
                                        icon: .file(file.url),
                                        detail: file.note,
                                        size: file.size,
                                        hasNoteColumn: hasNoteColumn,
                                        selection: cloud, isSelected: cloud.isSelected(file.url)
                                    )
                                    .padding(.leading, CloudFolderRow.indent)
                                }
                                .listRowSeparator(.hidden)
                            }
                        }
                        .listRowSeparator(.hidden)
                        Self.notes(cutShort: cloud.cutShort, sharedDownloads: cloud.sharedDownloads)
                    } header: {
                        SectionHeaderLine {
                            heading("On This Mac and in iCloud", Self.onThisMacNote)
                        } actions: {
                            SelectMenu(
                                list: listed.selectableRows, place: Text(Tool.cloud.title), selection: cloud,
                                removesDownloads: true
                            )
                        }
                    }
                }
            }
        }
        .accessibilityLabel(Text(Tool.cloud.title))
        .scrollBarBelowSectionHeaders()
        .selectAllQuestion(
            Text("Select everything in “\(asked?.names.last ?? "")”?"),
            notRecommended: Binding(
                get: { asked.map { _ in askedRows.notRecommendedAdded(by: cloud.selectedURLs).count } },
                set: { if $0 == nil { askingAbout = nil } }
            ),
            list: askedRows,
            selection: cloud,
            removesDownloads: true
        )
        .scanState(
            keepingHeader: phase(listed: listed), scan: cloud.scanRun, rows: cloud.files?.map { AnyHashable($0.id) }
        ) {
            if !searchText.isEmpty, cloud.files?.isEmpty == false, listed.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else if cloud.couldNotRead {
                ContentUnavailableView {
                    Label("iCloud Drive Could Not Be Read", systemImage: "lock")
                } description: {
                    switch accessHelp {
                    case .onceTurnedOn:
                        Text("Peel needs Full Disk Access to see what iCloud files are kept on this Mac. Turn it on from Home.")
                    case .afterARescan: Text(verbatim: UnreadableFoldersNotice.rescan)
                    case .none:
                        Text("macOS did not let Peel read it, so Peel cannot tell what iCloud files are kept on this Mac.")
                    }
                } actions: {
                    if accessHelp == .onceTurnedOn {
                        Button("Open Home") { Navigator.shared.requestedTool = .home }
                    }
                }
            } else if cloud.files?.isEmpty == true, cloud.hasMoreThanItRead {
                // The scan stopped early, so an empty list does not mean there is nothing to free.
                ContentUnavailableView {
                    Label("Nothing Found So Far", systemImage: "icloud")
                } description: {
                    VStack(spacing: 8) {
                        if cloud.cutShort != nil {
                            Text("There is more in iCloud Drive than Peel can read in the time it gives a scan, and nothing in the part it read is big enough to be worth freeing.")
                        }
                        if !whyPartlyRead.isEmpty {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(Self.partlyReadTitle)
                                InfoNote(about: Text(Self.partlyReadTitle), detail: partlyReadNote, isAlbum: false)
                            }
                        }
                        if !cloud.notRead.isEmpty {
                            UnreadableFoldersDetail(folders: cloud.notRead)
                        }
                        sharedDownloadsNote
                    }
                } actions: {
                    EmptyStateActions {
                        UnreadableFoldersActions(folders: cloud.notRead, needsFullDiskAccess: cloud.needsFullDiskAccess)
                    }
                }
            } else if cloud.files?.isEmpty == true, cloud.isNotSetUp {
                ContentUnavailableView {
                    Label("iCloud Drive Isn’t Set Up", systemImage: "icloud.slash")
                } description: {
                    Text("This account doesn’t use iCloud Drive on this Mac, so there is nothing here to free.")
                }
            } else if cloud.files?.isEmpty == true {
                ContentUnavailableView {
                    Label("Nothing to Free", systemImage: "checkmark.seal")
                } description: {
                    VStack(spacing: 8) {
                        Text("Peel found no file here that is safely in iCloud and big enough to be worth freeing.")
                        sharedDownloadsNote
                    }
                }
            }
        } skeleton: {
            CloudSkeleton()
        }
        .remembersSkeletonShape(of: .cloud) {
            cloud.files.map { _ in SkeletonShapes.counted([cloud.folders.count]) + skeletonNotices }
        }
        .columnSearch(
            text: $searchText, prompt: "Search iCloud Drive",
            when: cloud.files?.isEmpty == false || cloud.files == nil && !cloud.scanRun.wasStopped
                && SkeletonShapes.listed(0..<1, of: .cloud)
        )
        .edgeBar(.bottom) {
            if cloud.files?.isEmpty == false {
                RemovalBar(
                    selectedSize: cloud.selectedSize,
                    hasSelection: !cloud.selectedURLs.isEmpty,
                    isScanning: cloud.isScanning,
                    isWorking: cloud.isFreeing,
                    scan: cloud.scanRun,
                    isEnabled: cloud.selectedSize > 0 && !cloud.isFreeing,
                    onRemove: { isConfirming = true },
                    title: "Remove Downloads",
                    systemImage: "icloud.and.arrow.down",
                    notice: freed,
                    removal: (cloud.freeing, cloud.stopFreeing),
                    recordsInHistory: false
                )
            } else if cloud.files == nil, !cloud.scanRun.wasStopped, SkeletonShapes.listed(0..<1, of: .cloud) {
                FloatingBarRoom()
            }
        }
        .announcesScan(
            cloud.isScanning,
            found: cloud.summary,
            couldNotLook: cloud.couldNotLook,
            wasStopped: cloud.scanRun.wasStopped
        )
        .navigationTitle(Text(Tool.cloud.title))
        .toolbar {
            ToolbarItem {
                RescanButton(isDisabled: cloud.freeing.isMoving, scan: cloud.scanRun) {
                    await cloud.refresh()
                }
            }
        }
        .confirmationDialog(Text("Remove the downloads from this Mac?"), isPresented: $isConfirming) {
            Button("Remove Downloads") {
                Task {
                    let bytes = await cloud.freeSelected()
                    if !cloud.refusals.isEmpty {
                        leftAlone = LeftAlone(freed: bytes, refusals: cloud.refusals)
                    }
                    guard bytes > 0 else { return }
                    freed = BarNotice(figure: bytes.byteCount, words: "Freed")
                    AccessibilityNotification.Announcement(AttributedString(localized: "Freed \(bytes.byteCount) on this Mac.")).post()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This frees \(cloud.selectedSize.byteCount). Nothing is deleted from iCloud: the files stay there, Finder still lists them, and they download again when you open them, which takes an internet connection.")
        }
        .alert(
            leftAlone?.freed == 0 ? Text("No downloads were removed.") : Text("Some downloads couldn’t be removed."),
            isPresented: Binding(get: { leftAlone != nil }, set: { if !$0 { leftAlone = nil } }),
            presenting: leftAlone
        ) { _ in
            Button("OK") {}
        } message: { leftAlone in
            Text(verbatim: leftAlone.message)
        }
        .task {
            guard cloud.files == nil, !cloud.scanRun.isWaitedFor, !cloud.scanRun.wasStopped else { return }
            await cloud.refresh()
        }
        .rescanOnExclusionChange("CloudView") { await cloud.refresh() }
        .onChange(of: searchText) { closedInSearch = [] }
        .task(id: freed) {
            guard freed != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            freed = nil
        }
    }

    static let aboutCloud: LocalizedStringResource = "Files in iCloud that are also downloaded to this Mac. Remove Downloads takes away only the copy here; each file stays in iCloud and downloads again when you open it."
    static let onThisMacNote: LocalizedStringResource = "Finder still lists these files after their downloads are removed. Peel never deletes a file from iCloud."
    static let partlyReadTitle: LocalizedStringResource = "Peel did not read all of iCloud Drive"
    static let tooBigTitle: LocalizedStringResource = "iCloud Drive is too big to read in one scan"
    static let tooBigNote: LocalizedStringResource = "So this list is not all of it."

    /// Why the list may not hold all of iCloud Drive, a sentence for each reason, or none when Peel read all of it.
    static func whyPartlyRead(restNotRead: Bool, folders: [String]) -> [LocalizedStringResource] {
        var why: [LocalizedStringResource] = []
        if restNotRead {
            why.append("macOS kept Peel out of the rest, so this list may not be complete.")
        }
        if !folders.isEmpty {
            why.append("macOS kept Peel out of \(folders.formatted(.list(type: .and))), so this list may not be complete.")
        }
        return why
    }

    private var whyPartlyRead: [LocalizedStringResource] {
        Self.whyPartlyRead(restNotRead: cloud.readOnlyTheHomesFolders, folders: cloud.unreadableFolders)
    }

    private var accessHelp: FullDiskAccessHelp {
        home.fullDiskAccessHelp(isNeeded: cloud.needsFullDiskAccess)
    }

    /// The reasons, then what to do once Full Disk Access is on.
    private var partlyReadNote: Text {
        let next: String? = switch accessHelp {
        case .onceTurnedOn: home.needsRelaunchForFullDiskAccess ? HomeModel.reopenForFullDiskAccess : nil
        case .afterARescan: UnreadableFoldersNotice.rescan
        case .none: nil
        }
        let sentences = whyPartlyRead.map { String(localized: $0) } + [next].compactMap(\.self)
        return Text(verbatim: sentences.joined(separator: "\n\n"))
    }

    @ViewBuilder private var sharedDownloadsNote: some View {
        if cloud.sharedDownloads > 0 {
            Text(verbatim: Self.sharedDownloadsWords(cloud.sharedDownloads))
        }
    }

    /// What the list of downloads leaves out, under its rows.
    @ViewBuilder
    fileprivate static func notes(cutShort: CloudScan.CutShort?, sharedDownloads: Int) -> some View {
        if cutShort != nil || sharedDownloads > 0 {
            ListNotes {
                switch cutShort {
                case .listIsFull:
                    Text("Peel lists the biggest downloads, up to \(CloudStorage.maximumFiles.formatted()). The next ones show once you remove some of these.")
                        .barInSkeleton()
                case .ranOutOfTime:
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(tooBigTitle)
                            .barInSkeleton()
                        InfoNote(about: Text(tooBigTitle), detail: Text(tooBigNote), isAlbum: false)
                    }
                case nil:
                    EmptyView()
                }
                if sharedDownloads > 0 {
                    Text(verbatim: sharedDownloadsWords(sharedDownloads))
                        .barInSkeleton()
                }
            }
        }
    }

    static func sharedDownloadsWords(_ count: Int) -> String {
        String(inflecting: "Not listed: ^[\(count) download](inflect: true) sharing space with another copy. Removing one would free nothing.")
    }

    /// Whether the note column is on: while a listed download has a note, so the note is drawn beside it.
    static func hasNoteColumn(_ files: [CloudFile]) -> Bool {
        files.contains { $0.note != nil }
    }

    private func isOpen(_ folder: CloudFolder) -> Bool {
        searchText.isEmpty ? opened.contains(folder.url) : !closedInSearch.contains(folder.url)
    }

    private func toggle(_ folder: CloudFolder) {
        if searchText.isEmpty {
            opened.formSymmetricDifference([folder.url])
        } else {
            closedInSearch.formSymmetricDifference([folder.url])
        }
    }

    private func press(_ row: URL, in folders: [CloudFolder]) -> Bool {
        guard let folder = folders.first(where: { $0.url == row }) else {
            return cloud.toggle(row, among: Set(folders.flatMap(\.files).map(\.url)))
        }
        cloud.clickGroup(folder.files.selectableRows) { askingAbout = folder.id }
        return true
    }

    /// Opens or closes a folder, and leads from a file to its folder, as the arrow keys do in a list of Finder.
    private func open(_ row: URL, _ opens: Bool, in folders: [CloudFolder]) -> URL? {
        guard let folder = folders.first(where: { $0.url == row }) else {
            return opens ? nil : folders.first { $0.files.contains { $0.url == row } }?.url
        }
        guard isOpen(folder) != opens else { return nil }
        toggle(folder)
        return folder.url
    }

    private func phase(listed: [CloudFile]) -> ScanPhase {
        if cloud.files == nil { return cloud.scanRun.wasStopped ? .stopped : .scanning(.walk) }
        if !searchText.isEmpty, cloud.files?.isEmpty == false, listed.isEmpty { return .message }
        if cloud.couldNotRead { return .message }
        if cloud.files?.isEmpty == true { return .message }
        return .content
    }

    fileprivate static func partlyReadNotice(_ why: Text, needsFullDiskAccess: Bool) -> some View {
        Notice(title: Text(partlyReadTitle), detail: why, kind: needsFullDiskAccess ? .problem : .note) {
            UnreadableFoldersActions(folders: [], needsFullDiskAccess: needsFullDiskAccess)
        }
        .padding(.vertical, 6)
        .listRowSeparator(.hidden)
    }

    /// What stands around the downloads, for the skeleton: the notices on what Peel did not read and what it read in
    /// part, the notes under the list, and whether its rows keep a column for notes.
    private var skeletonNotices: [[Int]] {
        guard Self.saysWhatItDidNotReadAboveTheList(files: cloud.files) else { return [] }
        return [
            SkeletonNotice.kinds(unread: cloud.notRead, needsFullDiskAccess: false),
            whyPartlyRead.isEmpty ? [] : [cloud.needsFullDiskAccess ? 1 : 0],
            CloudSkeleton.notes(cutShort: cloud.cutShort, sharedDownloads: cloud.sharedDownloads),
            Self.hasNoteColumn(cloud.files ?? []) ? [0] : [],
        ]
    }

    /// Whether the notes on what Peel did not read stand above the list: only while it lists files, since with
    /// nothing listed the page's own message says what they would.
    static func saysWhatItDidNotReadAboveTheList(files: [CloudFile]?) -> Bool {
        files?.isEmpty == false
    }

    private var header: some View {
        PageHeader(systemImage: "icloud") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("iCloud Drive")
                    .pageTitle()
                InfoNote(about: Text("iCloud Drive"), detail: Text(Self.aboutCloud), isAlbum: false)
                    .beside(.title.bold())
            }
        } details: {
            EmptyView()
        } trailing: {
            ScanResults {
                if let total = cloud.total {
                    TotalLabel(total: total, caption: Text("on this Mac"))
                }
            }
        }
    }
}

/// The files one Remove Downloads left as they were, and what it freed.
private struct LeftAlone {
    let freed: Int64
    let refusals: [CloudRefusal]

    /// The first few files with the reason each stayed, as the alert after a removal lists them. Still Here, at the
    /// top of the page, lists them all.
    var message: String {
        RemovalFailureAlert.underTheirReasons(refusals.map { ($0.url.abbreviatedPath, $0.explanation(for:)) })
            .joined(separator: "\n\n")
    }
}

extension CloudFile {
    /// Why Peel doesn't recommend removing this download, said beside its row, or nil.
    var note: LocalizedStringResource? {
        isDesktopPicture
            ? "Not selected: it is the wallpaper, which macOS keeps open while it is shown, so its download can’t be removed now."
            : heldBack?.explanation
    }
}

/// iCloud Drive while its first scan runs: its folders, as many as last time, each closed.
private struct CloudSkeleton: View {
    private static let listIsFull = 1
    private static let ranOutOfTime = 2

    /// The notes under the downloads: why the list was cut short, and how many share their space.
    static func notes(cutShort: CloudScan.CutShort?, sharedDownloads: Int) -> [Int] {
        guard cutShort != nil || sharedDownloads > 0 else { return [] }
        return [cutShort.map { $0 == .listIsFull ? listIsFull : ranOutOfTime } ?? 0, sharedDownloads]
    }

    var body: some View {
        SkeletonList { Rows() }
            .scrollBarBelowSectionHeaders(true)
    }

    struct Rows: View {
        var body: some View {
            let unread = SkeletonShapes.part(1, of: .cloud, fresh: [])
            let partlyRead = SkeletonShapes.part(2, of: .cloud, fresh: []).first?.kind
            let notes = SkeletonShapes.part(3, of: .cloud, fresh: []).map(\.kind)
            let hasNoteColumn = !SkeletonShapes.part(4, of: .cloud, fresh: []).isEmpty
            SkeletonNotices(rows: unread, begins: true)
            if let partlyRead {
                CloudView.partlyReadNotice(Text(verbatim: ""), needsFullDiskAccess: partlyRead == 1)
                    .beginsSkeleton(unread.isEmpty)
            }
            Section {
                ForEach(SkeletonShapes.part(0, of: .cloud, fresh: Array(repeating: 0, count: 10))) { row in
                    HStack(alignment: .checkboxTitleLine, spacing: 5) {
                        NativeCheckbox(isOn: .constant(false), label: "")
                            .centeredOnALine()
                            .drawnInSkeleton(cornerRadius: 3.5)
                        CloudFolderLine(hasNoteColumn: hasNoteColumn) {
                            Image(systemName: "chevron.right")
                                .accessibilityHidden(true)
                                .drawnInSkeleton(cornerRadius: 2)
                        } icon: {
                            SkeletonIcon(size: AppIcon.inATable)
                        } name: {
                            SkeletonText(SkeletonWords.name(row.index))
                        } count: {
                            SkeletonText(SkeletonWords.detail(row.index))
                        } size: {
                            SkeletonText(SkeletonWords.size(row.index))
                        }
                    }
                    .tableRow(isFirst: row.index == 0)
                }
                .listRowSeparator(.hidden)
                CloudView.notes(
                    cutShort: notes.first == listIsFull
                        ? .listIsFull : notes.first == ranOutOfTime ? .ranOutOfTime : nil,
                    sharedDownloads: notes.last ?? 0
                )
            } header: {
                SectionHeaderLine {
                    heading("On This Mac and in iCloud", CloudView.onThisMacNote)
                } actions: {
                    SkeletonSelectMenu()
                }
                .beginsSkeleton(unread.isEmpty && partlyRead == nil)
            }
        }
    }
}
