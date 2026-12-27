import PeelCore
import SwiftUI

struct DuplicateList: View {
    @Environment(DuplicateLibrary.self) private var duplicates
    @Environment(ExclusionsStore.self) private var exclusions
    @Environment(\.openSettings) private var openSettings
    @State private var searchText = ""
    @State private var isConfirmingNewScan = false
    @State private var isShowingSettings = false

    var body: some View {
        let commands = commands
        BusyStage(isBusy: duplicates.isScanning, fade: .seconds(Motion.step.duration)) { stage in
            page(at: stage)
                .fadesInColumn(
                    whenRowsChange: stage == .idle
                        ? duplicates.scan.map { $0.groups.map(\.id) + $0.folderGroups.map(\.id) } ?? []
                        : nil
                )
        }
        .task { await duplicates.lookAtFolders() }
        .task(id: exclusions.revision) {
            await duplicates.leaveOut(exclusions.exclusions)
        }
        .modifier(SelectsInTheEditMenu(commands: commands))
        // Attached outside the `if`, so the column has a toolbar item before a scan as well. Without one, the
        // column gets no title bar section of its own, and the dividers between columns stop below the title bar.
        .toolbar {
            ToolbarItem {
                Menu {
                    if let commands {
                        SelectDuplicatesItems(commands: commands)
                    }
                } label: {
                    ToolbarMenuLabel(title: "Select", systemImage: "checklist")
                }
                .disabled(commands == nil)
                .help(Text("Select in the groups the list shows"))
            }
            ToolbarItem {
                Button("Scan Settings", systemImage: "slider.horizontal.3") { isShowingSettings = true }
                    .help(Text("Scan Settings"))
                    .popover(isPresented: $isShowingSettings, arrowEdge: .bottom) {
                        DuplicateScanForm {
                            isShowingSettings = false
                            requestScan()
                        }
                    }
            }
            ToolbarItem {
                RescanButton(isDisabled: !duplicates.canScan, title: "Scan", scan: duplicates) {
                    requestScan()
                }
            }
        }
        .confirmationDialog("Start a new scan?", isPresented: $isConfirmingNewScan) {
            Button("New Scan") { duplicates.startScan() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The list of duplicates and your selection are cleared. No files are moved.")
        }
        // A scan ends without a result only when it was stopped.
        .announcesScan(
            duplicates.isScanning,
            found: summary,
            couldNotLook: duplicates.scan?.exclusionsNotKnown == true ? "Peel Could Not Read Your Exclusions"
                : duplicates.scan?.readNothing != true ? nil
                : duplicates.scan.map { $0.unreadableLocations.isEmpty && $0.unreadFiles.isEmpty } == true
                    ? "Not Everything Could Be Searched"
                : "Not Everything Could Be Read",
            wasStopped: duplicates.scan == nil
        )
        .navigationTitle(Text(Tool.duplicates.title))
    }

    /// What the page says of the files a scan could not read.
    static func leftOut(_ count: Int) -> LocalizedStringResource {
        "Peel left out ^[\(count) file](inflect: true) it could not read."
    }

    /// The page at a stage of a scan: what the scan found waits for the bar to go.
    @ViewBuilder private func page(at stage: BusyTimeline.Stage) -> some View {
        @Bindable var duplicates = duplicates

        Group {
            if stage.saysBusy {
                DuplicateScanProgressView()
                    .centeredOnColumn()
            } else if stage != .idle {
                // Even empty, the column keeps a scroll view, or macOS 26 draws lines across it.
                Color.clear
                    .centeredOnColumn()
            } else if let scan = duplicates.scan {
                let folderGroups = scan.folderGroups.filter { $0.matches(searchText) }
                let groups = scan.groups.filter { $0.matches(searchText) }
                let local = groups.filter { $0.whyEveryCopyStays == nil }
                // The groups whose every copy syncs to other devices or is on a network disk, which Peel shows and
                // never moves, in sections of their own, so they never mix with what is on this Mac.
                let synced = groups.filter { $0.whyEveryCopyStays == .inTheCloud }
                let onANetworkDisk = groups.filter { $0.whyEveryCopyStays == .onADiskWithoutATrash }
                // Headings appear only when one of these, or a folder group, is listed. A list of files alone has none.
                List(selection: $duplicates.selection) {
                    if !folderGroups.isEmpty || local.count < groups.count {
                        if !folderGroups.isEmpty {
                            Section {
                                folderRows(folderGroups, opensTheList: true)
                            } header: {
                                Text("Folders")
                            }
                        }
                        if !local.isEmpty {
                            Section {
                                fileRows(local, opensTheList: folderGroups.isEmpty)
                            } header: {
                                Text("Files")
                            }
                        }
                        if !synced.isEmpty {
                            Section {
                                fileRows(synced, opensTheList: folderGroups.isEmpty && local.isEmpty)
                            } header: {
                                Text("Synced to Other Devices")
                            }
                        }
                        if !onANetworkDisk.isEmpty {
                            Section {
                                fileRows(
                                    onANetworkDisk,
                                    opensTheList: folderGroups.isEmpty && local.isEmpty && synced.isEmpty
                                )
                            } header: {
                                Text("On a Network Disk")
                            }
                        }
                    } else {
                        fileRows(local, opensTheList: false)
                    }
                }
                .accessibilityLabel(Text(Tool.duplicates.title))
                .scrollBarBelowSectionHeaders(
                    !scan.folderGroups.isEmpty || scan.groups.contains { $0.whyEveryCopyStays != nil }
                )
                .columnSearch(text: $searchText, prompt: "Search Duplicates", when: !scan.groups.isEmpty || !scan.folderGroups.isEmpty)
                .overlay {
                    if !(scan.groups.isEmpty && scan.folderGroups.isEmpty), groups.isEmpty, folderGroups.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                    } else if scan.exclusionsNotKnown {
                        ContentUnavailableView {
                            Label("Peel Could Not Read Your Exclusions", systemImage: "exclamationmark.triangle")
                        } description: {
                            Text("Peel compares nothing until it can read them or you start the list over in Settings, since it would read what you asked it to leave alone.")
                        } actions: {
                            Button("Open Peel Settings") { SettingsPane.exclusions.open(with: openSettings) }
                        }
                    } else if scan.readNothing {
                        // Shown instead of "No Duplicates": copies may be in folders Peel couldn't read, which are
                        // named, or in the chosen folders it set aside, each named with why.
                        ContentUnavailableView {
                            if scan.unreadableLocations.isEmpty, scan.unreadFiles.isEmpty {
                                Label("Not Everything Could Be Searched", systemImage: "exclamationmark.triangle")
                            } else {
                                Label("Not Everything Could Be Read", systemImage: "exclamationmark.triangle")
                            }
                        } description: {
                            if scan.needsFullDiskAccess || !scan.unreadableLocations.isEmpty {
                                UnreadableFoldersDetail(
                                    folders: scan.unreadableLocations, needsFullDiskAccess: scan.needsFullDiskAccess
                                )
                            }
                            if !scan.skippedLocations.isEmpty {
                                Text(verbatim: Self.reasons(scan.skippedLocations))
                            }
                            if !scan.unreadFiles.isEmpty {
                                Text(Self.leftOut(scan.unreadFiles.count))
                            }
                            if let leftOut = scan.leftOut {
                                Text(Self.title(for: leftOut))
                            }
                        } actions: {
                            EmptyStateActions {
                                UnreadableFoldersActions(
                                    folders: scan.unreadableLocations,
                                    needsFullDiskAccess: scan.needsFullDiskAccess
                                )
                            }
                        }
                    } else if scan.groups.isEmpty, scan.folderGroups.isEmpty, let leftOut = scan.leftOut {
                        ContentUnavailableView {
                            Label("All Results Left Out", systemImage: "eye.slash")
                        } description: {
                            VStack(spacing: 8) {
                                Text(Self.title(for: leftOut))
                                Text(verbatim: Self.whyEveryCopyStays(in: leftOut))
                            }
                        }
                    } else if scan.groups.isEmpty, scan.folderGroups.isEmpty {
                        ContentUnavailableView(
                            "No Duplicates",
                            systemImage: "checkmark.seal",
                            description: Text("No folders or files with identical contents were found.")
                        )
                    }
                }
            } else if duplicates.wasStopped {
                StoppedScan()
                    .centeredOnColumn()
            } else {
                ContentUnavailableView {
                    Label("Find Duplicate Files", systemImage: "doc.on.doc")
                } description: {
                    Text("Choose folders and scan. Peel compares contents, so only exact copies are found, folders included.")
                } actions: {
                    Button("Scan Settings") { isShowingSettings = true }
                }
                .centeredOnColumn()
            }
        }
        .motion(.step, value: stage.saysBusy)
    }

    static func title(for leftOut: DuplicateScan.LeftOut) -> LocalizedStringResource {
        "Left out: ^[\(leftOut.groups) group](inflect: true) in which every copy stays"
    }

    static func whyEveryCopyStays(in leftOut: DuplicateScan.LeftOut) -> String {
        var others = leftOut.reasons
        let reasons: [(HoldBack, LocalizedStringResource)] = [
            (.holdsWhatAToolKeeps, "A copy stays where an app or a tool looks for it by name: \(leftOut.keepers.formatted(.list(type: .and)))."),
            (.inAFolderYouKeep, "A copy stays in a folder whose copies you keep, as you chose in Scan Settings."),
            (.inTheCloud, "A copy that syncs to your other devices stays."),
            (.keepsWhatTheOthersLack, "A copy with Finder tags, a Finder comment, or a resource fork the others lack stays."),
        ].filter { others.remove($0.0) != nil }
        return (reasons.map(\.1)
            + (others.isEmpty ? [] : ["A copy that nothing can move stays, such as one that is locked or on a disk that can only be read."]))
            .map { String(localized: $0) }
            .joined(separator: "\n")
    }

    /// What VoiceOver hears when the copies a scan found would all stay.
    static func words(for reason: DuplicateScan.NothingMoves) -> AttributedString {
        switch reason {
        case .everyOtherCopySyncs: AttributedString(localized: "Nothing to move: every other copy syncs to your other devices.")
        case .theOthersAreShared:
            AttributedString(localized: "Nothing to move: the other copies are in /Users/Shared, which every account on this Mac may use, so Peel suggests none of them.")
        case .theOthersStay: AttributedString(localized: "Nothing to move: Peel keeps every other copy where it is.")
        }
    }

    private var summary: AttributedString? {
        guard let scan = duplicates.scan else { return duplicates.summary }
        return Self.summary(of: scan, found: duplicates.summary)
    }

    static func summary(of scan: DuplicateScan, found: AttributedString?) -> AttributedString? {
        var words = [found ?? scan.whyNothingMoves.map(Self.words(for:))].compactMap(\.self)
        guard !words.isEmpty || scan.leftOut != nil else { return nil }
        if !scan.unreadableLocations.isEmpty {
            let count = scan.unreadableLocations.count
            words.append(AttributedString(localized: "Peel couldn’t look in ^[\(count) folder](inflect: true)."))
        }
        if !scan.skippedLocations.isEmpty {
            words.append(AttributedString(localized: "Some folders couldn’t be searched."))
        }
        if let leftOut = scan.leftOut { words.append(AttributedString(localized: title(for: leftOut))) }
        return words.joinedAsSentences()
    }

    /// Each folder set aside and why, as many as an alert lists.
    static func reasons(_ folders: [DuplicateScan.FolderSetAside]) -> String {
        RemovalFailureAlert.underTheirReasons(folders.map { ($0.url.abbreviatedPath, $0.reason.explanation(for:)) })
            .joined(separator: "\n\n")
    }

    /// Select Recommended and Deselect All over the groups the list shows, and nil while it shows none or some move.
    /// There is no Select All: one copy of every group always stays.
    private var commands: DuplicateCommands? {
        guard let scan = duplicates.scan, !duplicates.isRemoving else { return nil }
        let commands = DuplicateCommands(
            duplicates: duplicates, groups: scan.groups.filter { $0.matches(searchText) },
            folderGroups: scan.folderGroups.filter { $0.matches(searchText) }
        )
        return commands.groups.isEmpty && commands.folderGroups.isEmpty ? nil : commands
    }

    /// A new scan clears what the last one found, so it asks first when there is something to lose.
    private func requestScan() {
        if let scan = duplicates.scan, !scan.groups.isEmpty || !scan.folderGroups.isEmpty {
            isConfirmingNewScan = true
        } else {
            duplicates.startScan()
        }
    }

    private func folderRows(_ groups: [DuplicateFolderGroup], opensTheList: Bool) -> some View {
        SectionRows(data: groups, opensTheList: opensTheList) { group in
            DuplicateFolderGroupRow(group: group)
                .tag(DuplicateRow.folder(group.id))
        }
    }

    private func fileRows(_ groups: [DuplicateGroup], opensTheList: Bool) -> some View {
        SectionRows(data: groups, opensTheList: opensTheList) { group in
            DuplicateGroupRow(group: group)
                .tag(DuplicateRow.file(group.id))
        }
    }
}

private struct DuplicateFolderGroupRow: View {
    let group: DuplicateFolderGroup

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder.fill")
                .font(.system(size: 20))
                .rowTint(Color.accentColor)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: group.folders[0].url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 8) {
                    Label {
                        Text(group.folders.count, format: .number)
                    } icon: {
                        Image(systemName: "folder.badge.plus")
                    }
                    .labelStyle(.inline)
                    .accessibilityLabel(Text("^[\(group.folders.count) copy](inflect: true)"))
                    Text("^[\(group.fileCount) file](inflect: true)")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Text(group.reclaimableSize.byteCount)
                .rowFigure()
        }
        .padding(.vertical, 2)
    }
}

private struct DuplicateGroupRow: View {
    let group: DuplicateGroup

    var body: some View {
        HStack(spacing: 10) {
            AppIcon(url: group.files[0].url)
                .frame(width: AppIcon.inAList, height: AppIcon.inAList)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: group.files[0].url.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 8) {
                    Label {
                        Text(group.files.count, format: .number)
                    } icon: {
                        Image(systemName: "doc.on.doc")
                    }
                    .labelStyle(.inline)
                    // The symbol is what says the number counts copies.
                    .accessibilityLabel(Text("^[\(group.files.count) copy](inflect: true)"))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            if let reason = group.whyEveryCopyStays {
                // Nothing here frees space on this Mac: the figure is the copies' size, with the symbol that says
                // why they stay, the cloud only when every copy syncs through one.
                Label {
                    Text(group.size.byteCount)
                } icon: {
                    Image(systemName: reason == .inTheCloud
                        ? DuplicateFile.syncSymbol(throughACloud: group.files.allSatisfy(\.syncsThroughACloud))
                        : reason.symbolOfACopy)
                }
                .labelStyle(.inline)
                .rowFigure()
            } else {
                Text(group.reclaimableSize.byteCount)
                    .rowFigure()
            }
        }
        .padding(.vertical, 2)
    }
}

private struct DuplicateCommands {
    let duplicates: DuplicateLibrary
    let groups: [DuplicateGroup]
    let folderGroups: [DuplicateFolderGroup]

    /// Reads the selection, so only a view of its own asks for it: the list would be built again at every checkbox.
    var forTheMenus: SelectCommands {
        SelectCommands(
            part: MenuCommand(
                title: "Select Recommended",
                isEnabled: !folderGroups.allSatisfy(\.suggestedFolders.isEmpty)
                    || !groups.allSatisfy(\.suggestedFiles.isEmpty)
            ) { duplicates.selectRecommended(in: groups, folderGroups) },
            all: MenuCommand(title: "Select All", isEnabled: false) {},
            none: MenuCommand(title: "Deselect All", isEnabled: duplicates.selectedCount > 0) {
                duplicates.deselectAll(in: groups, folderGroups)
            }
        )
    }
}

private struct SelectDuplicatesItems: View {
    let commands: DuplicateCommands

    var body: some View {
        let commands = commands.forTheMenus
        ForEach([commands.part, commands.none].compactMap(\.self), id: \.title.key) { command in
            Button(String(localized: command.title), action: command.perform)
                .disabled(!command.isEnabled)
        }
    }
}

/// Offers the commands of the Select menu in the Edit menu too, where the keyboard reaches them.
private struct SelectsInTheEditMenu: ViewModifier {
    @Environment(\.pageStanding) private var standing
    let commands: DuplicateCommands?

    func body(content: Content) -> some View {
        content.focusedSceneValue(\.selectRows, commands?.forTheMenus.from(standing))
    }
}
