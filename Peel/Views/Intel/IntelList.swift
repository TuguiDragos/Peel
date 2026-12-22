import PeelCore
import SwiftUI

struct IntelList: View {
    @Environment(IntelLibrary.self) private var intel
    @Environment(AppLibrary.self) private var library
    @Environment(BackgroundItemLibrary.self) private var backgroundItems
    @State private var isRescanning = false
    @State private var searchText = ""
    @Environment(HomeModel.self) private var home
    @State private var counted = ClosedFolders()

    private var closedNow: ClosedFolders.Question {
        ClosedFolders.Question(folders: unread + closedJobFiles, access: home.fullDiskAccess)
    }

    private var accessHelp: FullDiskAccessHelp {
        home.fullDiskAccessHelp(
            isNeeded: needsFullDiskAccess, isStillClosed: counted.closed(for: closedNow).byPrivacy > 0
        )
    }

    var body: some View {
        @Bindable var intel = intel
        let matching = intel.findings.filter { $0.matches(searchText) }
        let byKind = Dictionary(grouping: matching, by: \.kind)

        let notesAbove = !intel.findings.isEmpty && (!HostArchitecture.isAppleSilicon || unreadParts != nil)
        let firstKind = IntelFinding.Kind.allCases.first { byKind[$0] != nil }
        List(selection: $intel.selection) {
            if !HostArchitecture.isAppleSilicon, !intel.findings.isEmpty {
                // On an Intel Mac the findings are still listed, because they matter on a future Apple silicon Mac.
                Notice(
                    title: Text("Intel software runs natively here"),
                    detail: Text("This Mac has an Intel processor, so nothing listed needs Rosetta."),
                    kind: .note
                ) {}
                .listRowSeparator(.hidden)
            }
            if !intel.findings.isEmpty, let unread = unreadParts {
                Notice(
                    title: Text("Not everything could be read"), detail: unread,
                    kind: accessHelp == .onceTurnedOn ? .problem : .note
                ) {
                    unreadActions
                }
                .padding(.vertical, 6)
                .listRowSeparator(.hidden)
            }
            ForEach(IntelFinding.Kind.allCases, id: \.self) { kind in
                if let findings = byKind[kind] {
                    Section {
                        SectionRows(data: findings, opensTheList: !notesAbove && kind == firstKind) { finding in
                            IntelRow(finding: finding)
                                .tag(finding.id)
                        }
                    } header: {
                        Text(kind.title)
                    }
                }
            }
        }
        .accessibilityLabel(Text(Tool.intel.title))
        .scrollBarBelowSectionHeaders(!intel.findings.isEmpty)
        .scanState(
            phase(matching), isRescanning: isRescanning, scan: intel.scanRun,
            rows: intel.scan?.findings.map { AnyHashable($0.id) }
        ) {
            if !searchText.isEmpty, matching.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else if intel.findings.isEmpty, let unread = unreadParts {
                ContentUnavailableView {
                    Label("Not Everything Could Be Read", systemImage: "exclamationmark.triangle")
                } description: {
                    unread
                } actions: {
                    EmptyStateActions { unreadActions }
                }
            } else if intel.findings.isEmpty {
                let empty = Self.empty(
                    onAppleSilicon: HostArchitecture.isAppleSilicon,
                    settingsListsIntelApps: DeviceInfo.listsIntelBasedApps
                )
                let note = empty.note.map { Text($0) }
                let info = InfoNote(
                    about: Text(empty.title),
                    detail: note.dropFirst().reduce(note[0]) { Text("\($0)\n\n\($1)") },
                    isAlbum: false
                )
                ContentUnavailableView {
                    Label {
                        TitleBesideItsNote {
                            Text(empty.title)
                            info
                        }
                    } icon: {
                        Image(systemName: "checkmark.seal")
                    }
                } description: {
                    Text("Peel looked at your apps, what they carry, and your command-line tools.")
                } actions: {
                    if DeviceInfo.listsIntelBasedApps {
                        Button("Open System Settings") { NSWorkspace.shared.open(DeviceInfo.aboutURL) }
                    }
                }
            }
        } skeleton: {
            IntelSkeleton()
        }
        .remembersSkeletonShape(of: .intel) {
            IntelSkeleton.shape(of: intel.scan?.findings).map { $0 + [skeletonNotices] }
        }
        .columnSearch(
            text: $searchText, prompt: "Search Intel Software",
            when: !intel.findings.isEmpty
                || isFirstScan && SkeletonShapes.listed(0..<IntelFinding.Kind.allCases.count, of: .intel)
        )
        .navigationTitle(Text(Tool.intel.title))
        .announcesScan(
            intel.isScanning,
            found: intel.summary,
            couldNotLook: intel.findings.isEmpty && unreadParts != nil ? "Not Everything Could Be Read" : nil,
            wasStopped: intel.scanRun.wasStopped
        )
        .toolbar {
            ToolbarItem {
                RescanButton(isRunning: $isRescanning, isDisabled: !library.hasLoaded, scan: intel.scanRun) {
                    await scan()
                }
            }
        }
        .task(id: closedNow) { counted = await .counting(closedNow) }
        // What the page lists can change from other pages and other apps, and a scan costs little, so once read it
        // looks again, quietly, each time it is shown and each time Peel comes forward.
        .task(id: library.revision) {
            guard library.hasLoaded else { return }
            guard intel.scan == nil else {
                await intel.readAgain(installedApps: library.apps, knownSizes: library.sizes)
                return
            }
            guard !intel.scanRun.wasStopped else { return }
            await scan()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard library.hasLoaded else { return }
            Task { await intel.readAgain(installedApps: library.apps, knownSizes: library.sizes) }
        }
        .rescanOnExclusionChange("IntelList") { await scan() }
        .rescanAfterPutBack(.intel) { await scan() }
    }

    /// While the page's first scan runs and hasn't been stopped.
    private var isFirstScan: Bool {
        intel.scan == nil && !intel.scanRun.wasStopped
    }

    private func phase(_ matching: [IntelFinding]) -> ScanPhase {
        if intel.scan == nil { return intel.scanRun.wasStopped ? .stopped : .scanning(.walk) }
        if !searchText.isEmpty, matching.isEmpty { return .message }
        if intel.findings.isEmpty { return .message }
        return .content
    }

    private func scan() async {
        await intel.refresh(installedApps: library.apps, knownSizes: library.sizes)
    }

    /// What Peel couldn't read for this page: the apps the Applications list couldn't, and what the scan couldn't.
    private var unread: [URL] {
        library.unreadable + (intel.scan?.unreadable ?? [])
    }

    private var closedJobFiles: [URL] {
        intel.scan?.closedJobs.compactMap(\.plistURL) ?? []
    }

    /// The notice about what Peel could not read, as the page's skeleton keeps it.
    private var skeletonNotices: [Int] {
        guard !intel.findings.isEmpty, unreadParts != nil else { return [] }
        let buttons = (library.listOfFoldersUnreadable ? 1 : 0) + (unread.isEmpty && closedJobFiles.isEmpty ? 0 : 1)
            + (accessHelp == .onceTurnedOn ? 1 : 0) + (intel.scan?.closedJobs.isEmpty == false ? 1 : 0)
        return [SkeletonNotice.kind(buttons: buttons, isPadded: true)]
    }

    private var needsFullDiskAccess: Bool {
        library.unreadableNeedsFullDiskAccess || intel.scan?.needsFullDiskAccess == true
    }

    /// What Peel couldn't read, a paragraph for each kind, or nil when it read everything.
    private var unreadParts: Text? {
        let paths = unread.map(\.abbreviatedPath)
        let jobFiles = closedJobFiles.map(\.abbreviatedPath)
        let parts = (library.listOfFoldersUnreadable
                ? [Text(verbatim: library.unreadableListOfFolders(saying: String(localized: "Peel can’t read its list of app folders, so it didn’t look at the apps in the folders you added.")))] : [])
            + (paths.isEmpty ? [] : [Text(Self.unreadFolders(
                count: paths.count, onAppleSilicon: HostArchitecture.isAppleSilicon
            ))])
            + (jobFiles.isEmpty ? [] : [Text(Self.unreadJobFiles(
                count: jobFiles.count, onAppleSilicon: HostArchitecture.isAppleSilicon
            ))])
            + (UnreadableFoldersNotice.reason(
                count: paths.count + jobFiles.count, closed: counted.closed(for: closedNow), help: accessHelp
            ).map { [Text(verbatim: $0)] } ?? [])
            + (intel.scan?.unansweredJobs.missingJobsNote.map { [Text($0)] } ?? [])
        guard let first = parts.first else { return nil }
        return parts.dropFirst().reduce(first) { Text("\($0)\n\n\($1)") }
    }

    /// What may be in folders Peel did not read: Intel code needs Rosetta only on Apple silicon.
    static func unreadFolders(count: Int, onAppleSilicon: Bool) -> LocalizedStringResource {
        switch (count == 1, onAppleSilicon) {
        case (true, true): "Peel did not read a folder, so something there may need Rosetta."
        case (false, true): "Peel did not read \(count) folders, so something there may need Rosetta."
        case (true, false): "Peel did not read a folder, so something there may be built for Intel only."
        case (false, false): "Peel did not read \(count) folders, so something there may be built for Intel only."
        }
    }

    /// The empty page's title, and what its circled i says. It claims only what Peel looked at: Intel plug-ins can be
    /// missed, and the macOS 27 release notes say some may not appear even in System Settings.
    static func empty(
        onAppleSilicon: Bool, settingsListsIntelApps: Bool
    ) -> (title: LocalizedStringResource, note: [LocalizedStringResource]) {
        let places: LocalizedStringResource = onAppleSilicon
            ? "Nothing Peel looked at needs Rosetta: the apps in the Applications folders and the folders you added in Settings, what they carry inside, the plug-ins, the drivers, the background items, the Java runtimes, and the tools in /usr/local, /opt/homebrew, /opt/local, ~/bin, and ~/.local/bin."
            : "Nothing Peel looked at is built for Intel only: the apps in the Applications folders and the folders you added in Settings, what they carry inside, the plug-ins, the drivers, the background items, the Java runtimes, and the tools in /usr/local, /opt/local, ~/bin, and ~/.local/bin."
        let settingsList: LocalizedStringResource =
            "The Intel-based Apps list in System Settings > General > About names the apps macOS 28 won’t run, including some outside the folders Peel looks in."
        return (
            onAppleSilicon ? "Nothing Needs Rosetta" : "Nothing Built for Intel Only",
            settingsListsIntelApps ? [places, settingsList] : [places]
        )
    }

    static func unreadJobFiles(count: Int, onAppleSilicon: Bool) -> LocalizedStringResource {
        switch (count == 1, onAppleSilicon) {
        case (true, true):
            "Peel did not read the file of a background job, so it cannot tell whether what it runs needs Rosetta."
        case (false, true):
            "Peel did not read the files of \(count) background jobs, so it cannot tell whether what they run needs Rosetta."
        case (true, false):
            "Peel did not read the file of a background job, so it cannot tell whether what it runs is built for Intel only."
        case (false, false):
            "Peel did not read the files of \(count) background jobs, so it cannot tell whether what they run is built for Intel only."
        }
    }

    @ViewBuilder
    private var unreadActions: some View {
        if library.listOfFoldersUnreadable {
            StartOverButton(file: library.foldersFile, startedOver: "Started the list of app folders over.") {
                library.startFoldersOver()
            }
        }
        UnreadableFoldersActions(folders: unread + closedJobFiles, needsFullDiskAccess: accessHelp == .onceTurnedOn)
        if let job = intel.scan?.closedJobs.first {
            Button("Review in Background Items") {
                backgroundItems.selection = job.id
                Navigator.shared.requestedTool = .backgroundItems
            }
        }
    }
}

private struct IntelRow: View {
    let finding: IntelFinding

    var body: some View {
        IntelRowLayout {
            AppIcon(url: finding.url)
        } name: {
            Text(verbatim: finding.name)
        } caption: {
            if let caption = finding.rowCaption {
                Text(verbatim: caption)
            }
        } size: {
            Text(finding.size.byteCount)
        }
    }
}

/// How a row of Intel Software is laid out, for a finding and for its skeleton alike.
private struct IntelRowLayout<Icon: View, Name: View, Caption: View, Size: View>: View {
    @ViewBuilder let icon: Icon
    @ViewBuilder let name: Name
    @ViewBuilder let caption: Caption
    @ViewBuilder let size: Size

    var body: some View {
        HStack(spacing: 10) {
            icon
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                name
                    .lineLimit(1)
                    .truncationMode(.middle)
                caption
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            size
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

/// Intel Software while its first scan runs: a section for each kind it listed last time, each row with a second line
/// where it had one.
private struct IntelSkeleton: View {
    var body: some View {
        let kinds = IntelFinding.Kind.allCases
        let parts = kinds.indices.map {
            SkeletonShapes.part($0, of: .intel, fresh: $0 == 0 ? Array(repeating: 0, count: 12) : [])
        }
        let first = parts.firstIndex { !$0.isEmpty }
        // On an Intel Mac a note says nothing listed needs Rosetta, over whatever is listed.
        let intelMac = first != nil && !HostArchitecture.isAppleSilicon
        let notices = SkeletonShapes.part(kinds.count, of: .intel, fresh: [])
        SkeletonList {
            if intelMac {
                SkeletonNotice(kind: SkeletonNotice.kind(buttons: 0, isPadded: false))
            }
            SkeletonNotices(rows: notices)
            ForEach(kinds.indices, id: \.self) { index in
                if !parts[index].isEmpty {
                    Section {
                        SectionRows(
                            data: parts[index], opensTheList: index == first && !intelMac && notices.isEmpty
                        ) { row in
                            IntelRowLayout {
                                SkeletonIcon(size: 28)
                            } name: {
                                SkeletonText(SkeletonWords.name(row.id))
                            } caption: {
                                if row.kind == 1 {
                                    SkeletonText(SkeletonWords.caption(row.id))
                                }
                            } size: {
                                SkeletonText(SkeletonWords.size(row.id))
                            }
                        }
                    } header: {
                        SkeletonText(String(localized: kinds[index].title))
                    }
                }
            }
        }
        .scrollBarBelowSectionHeaders(true)
    }

    /// The page's shape: for each kind, whether each of its findings has a second line.
    static func shape(of findings: [IntelFinding]?) -> [[Int]]? {
        findings.map { findings in
            IntelFinding.Kind.allCases.map { kind in
                findings.filter { $0.kind == kind }.map { $0.rowCaption == nil ? 0 : 1 }
            }
        }
    }
}
