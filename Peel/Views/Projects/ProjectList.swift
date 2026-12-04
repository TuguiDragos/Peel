import PeelCore
import SwiftUI

struct ProjectList: View {
    static let cutShortTitle: LocalizedStringResource = "Some projects may be missing"

    static func cutShortNote(_ folders: String) -> LocalizedStringResource {
        "Peel stopped after \(folders) folders in one of the folders you chose. Choose the folder your projects are in to see them."
    }

    @Environment(ProjectLibrary.self) private var projects
    @State private var isRescanning = false
    @State private var searchText = ""

    private var isShowingRefusal: Binding<Bool> {
        Binding(
            get: { !projects.refused.isEmpty },
            set: { if !$0 { projects.clearRefusals() } }
        )
    }

    private var listed: [ProjectGroup] {
        let all = projects.groups ?? []
        guard !searchText.isEmpty else { return all }
        return all.filter { group in
            SearchText.matches(group.name, searchText)
                || group.artifacts.contains { $0.matches(searchText) }
        }
    }

    var body: some View {
        @Bindable var projects = projects
        let filtered = listed

        List(selection: $projects.selection) {
            if !filtered.isEmpty {
                UnreadableFoldersNotice(folders: projects.unreadable, needsFullDiskAccess: projects.needsFullDiskAccess)
                SkippedFolderNotices(crowded: projects.crowded, cutShort: [], subject: .files)
            }
            if !projects.unsearchable.isEmpty, !filtered.isEmpty {
                Notice(
                    title: Text("Some folders couldn’t be searched"),
                    detail: Text(verbatim: Self.reasons(projects.unsearchable)),
                    kind: .note
                ) {}
                .padding(.vertical, 6)
                .listRowSeparator(.hidden)
            }
            ForEach(filtered) { group in
                ProjectRow(group: group)
            }
            .listRows()
        }
        .accessibilityLabel(Text(Tool.projects.title))
        .scanState(
            phase(filtered), isRescanning: isRescanning, scan: projects.scanRun,
            rows: projects.groups?.map { AnyHashable($0.id) }
        ) {
            if projects.folders.isEmpty {
                NoProjectFolders(suggested: projects.suggestedFolders) {
                    Task { await projects.addFolder() }
                } add: { folder in
                    Task { await projects.add([folder]) }
                }
            } else if !searchText.isEmpty, projects.groups?.isEmpty == false, filtered.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else if projects.groups?.isEmpty == true, projects.needsFullDiskAccess || !projects.unreadable.isEmpty {
                ContentUnavailableView {
                    Label("Not Everything Could Be Read", systemImage: "exclamationmark.triangle")
                } description: {
                    UnreadableFoldersDetail(
                        folders: projects.unreadable, needsFullDiskAccess: projects.needsFullDiskAccess
                    )
                    unsearchableReasons
                } actions: {
                    EmptyStateActions {
                        UnreadableFoldersActions(
                            folders: projects.unreadable,
                            needsFullDiskAccess: projects.needsFullDiskAccess
                        )
                    }
                }
            } else if projects.groups?.isEmpty == true, !projects.unsearchable.isEmpty {
                ContentUnavailableView {
                    Label("Not Everything Could Be Searched", systemImage: "exclamationmark.triangle")
                } description: {
                    unsearchableReasons
                }
            } else if projects.groups?.isEmpty == true {
                ContentUnavailableView(
                    "Nothing Built Here",
                    systemImage: "checkmark.seal",
                    description: Text("No build output was found in the folders you chose.")
                )
            }
        } skeleton: {
            SkeletonList {
                SkeletonNotices(rows: SkeletonShapes.part(1, of: .projects, fresh: []))
                ForEach(SkeletonShapes.part(0, of: .projects, fresh: Array(repeating: 1, count: 12))) { row in
                    SkeletonToolRow(row: row, hasDetails: row.kind == 1)
                }
                .listRows()
            }
        }
        .remembersSkeletonShape(of: .projects) {
            projects.groups.map { [$0.prefix(SkeletonShapes.most).map(Self.skeletonKind), skeletonNotices] }
        }
        .columnSearch(
            text: $searchText, prompt: "Search Build Artifacts",
            when: projects.groups?.isEmpty == false || projects.groups == nil && !projects.scanRun.wasStopped
                && !projects.folders.isEmpty && SkeletonShapes.listed(0..<1, of: .projects)
        )
        .edgeBar(.bottom, holdsWords: true) {
            Group {
                if projects.wasCutShort {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(Self.cutShortTitle)
                        InfoNote(
                            about: Text(Self.cutShortTitle),
                            detail: Text(Self.cutShortNote(ProjectArtifacts.maximumFolders.formatted())),
                            isAlbum: false
                        )
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .transition(.opacity)
                }
            }
            .motion(.settle, .movement, value: projects.wasCutShort)
        }
        .alert(projects.refused.count == 1 ? "That folder can’t be searched." : "These folders can’t be searched.", isPresented: isShowingRefusal) {
            Button("OK") {}
        } message: {
            Text(verbatim: Self.reasons(projects.refused))
        }
        .navigationTitle(Text(Tool.projects.title))
        .announcesScan(
            projects.isScanning,
            found: projects.summary,
            couldNotLook: projects.folders.isEmpty ? "No Folders Yet"
                : !projects.unreadable.isEmpty ? "Not Everything Could Be Read"
                : !projects.unsearchable.isEmpty ? "Not Everything Could Be Searched" : nil,
            wasStopped: projects.scanRun.wasStopped
        )
        .toolbar {
            ToolbarItem {
                Menu {
                    // The title says what the item does. A bare path would read as a list of folders, and in macOS 27
                    // and later AppKit typically hides menu item images (`NSMenuItem.h`), so the symbol may not show.
                    ForEach(projects.folders, id: \.self) { folder in
                        Button("Stop Looking in \(folder.abbreviatedPath)", systemImage: "minus.circle") {
                            Task { await projects.removeFolder(folder) }
                        }
                    }
                    if !projects.folders.isEmpty {
                        Divider()
                    }
                    Button("Add Folder…", systemImage: "plus") {
                        Task { await projects.addFolder() }
                    }
                } label: {
                    ToolbarMenuLabel(title: "Folders", systemImage: "folder")
                }
                .help(Text("The folders Peel looks through"))
            }
            ToolbarItem {
                SelectOnEveryPage(
                    pages: SelectablePages(filtered.map { ($0.page, $0.artifacts.selectableRows) }),
                    selection: projects
                ) { page in
                    guard projects.selection == nil, let group = filtered.first(where: { $0.page == page }) else {
                        return
                    }
                    projects.selection = group.id
                }
            }
            ToolbarItem {
                RescanButton(
                    isRunning: $isRescanning,
                    isDisabled: projects.folders.isEmpty || projects.isRemoving,
                    scan: projects.scanRun
                ) {
                    await projects.refresh()
                }
            }
        }
        .task {
            await projects.readSuggestions()
            await projects.refreshUnlessScanned(within: ProjectLibrary.scanAgainAfter)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                await projects.readSuggestions()
                await projects.refreshUnlessScanned(within: ProjectLibrary.scanAgainAfter)
            }
        }
        .rescanOnExclusionChange("ProjectList") { await projects.refresh() }
        .rescanAfterPutBack(.projects) { await projects.refresh() }
    }

    @ViewBuilder private var unsearchableReasons: some View {
        if !projects.unsearchable.isEmpty {
            Text(verbatim: Self.reasons(projects.unsearchable))
        }
    }

    static func reasons(_ folders: [(url: URL, reason: ProjectArtifacts.Refusal)]) -> String {
        RemovalFailureAlert.underTheirReasons(folders.map { ($0.url.abbreviatedPath, $0.reason.explanation(for:)) })
            .joined(separator: "\n\n")
    }

    /// The notices over the projects, as the page's skeleton keeps them.
    private var skeletonNotices: [Int] {
        guard projects.groups?.isEmpty == false else { return [] }
        var notices: [Int] = []
        if !projects.unreadable.isEmpty {
            notices.append(SkeletonNotice.kind(buttons: projects.needsFullDiskAccess ? 2 : 1, isPadded: true))
        }
        notices += Array(repeating: SkeletonNotice.kind(buttons: 1, isPadded: false), count: projects.crowded.count)
        if !projects.unsearchable.isEmpty {
            notices.append(SkeletonNotice.kind(buttons: 0, isPadded: true))
        }
        return notices
    }

    /// What a project's row is like, for the page's skeleton: whether it has a line of details.
    private static func skeletonKind(of group: ProjectGroup) -> Int {
        group.lastChange == ProjectArtifacts.LastChange.none ? 0 : 1
    }

    private func phase(_ filtered: [ProjectGroup]) -> ScanPhase {
        if projects.folders.isEmpty { return .message }
        if !searchText.isEmpty, projects.groups?.isEmpty == false, filtered.isEmpty { return .message }
        if projects.groups == nil { return projects.scanRun.wasStopped ? .stopped : .scanning(.walk) }
        if projects.groups?.isEmpty == true { return .message }
        return .content
    }
}

private struct ProjectRow: View {
    let group: ProjectGroup

    var body: some View {
        ToolRow(systemImage: "folder") {
            Text(verbatim: group.name)
                .lineLimit(1)
        } details: {
            switch group.lastChange {
            case .recently:
                StatusLabel(title: Text("Changed in the last 7 days"), systemImage: "hand.raised", tint: .accentColor)
            case .at(let last):
                Text("Last changed \(last, format: .sinceNow)")
                    .lineLimit(1)
            case .notKnown:
                Text("Too large to tell when it last changed")
            case .notReadInTime:
                Text("Took too long to tell when it last changed")
            case .none:
                EmptyView()
            }
        } trailing: {
            Text(group.total.text)
                .rowFigure()
        }
    }
}
