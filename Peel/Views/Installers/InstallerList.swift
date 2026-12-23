import AppKit
import PeelCore
import SwiftUI

struct InstallerList: View {
    @Environment(AppLibrary.self) private var library
    @Environment(InstallerLibrary.self) private var installers
    @Environment(HelperModel.self) private var helper

    /// The kinds to list. During a search, a kind is kept when its title or any of its items matches.
    private var listed: [InstallerItem.Kind] {
        installers.sections.filter { !installers.shownItems(in: $0).isEmpty }
    }

    var body: some View {
        @Bindable var installers = installers
        let filtered = listed

        List(selection: $installers.selection) {
            // With nothing listed, the page's own message says what these would.
            if !filtered.isEmpty {
                UnreadableFoldersNotice(
                    folders: installers.unreadable, needsFullDiskAccess: installers.needsFullDiskAccess
                )
                SkippedFolderNotices(crowded: installers.crowded, cutShort: [], subject: .files)
                // On macOS 27 these folders are rows at the end of the list.
                if #unavailable(macOS 27), !installers.keptElsewhere.isEmpty {
                    Self.keptElsewhereNotice(keptElsewhere)
                }
            }
            ForEach(filtered, id: \.self) { kind in
                let items = installers.shownItems(in: kind)
                SectionRow(
                    kind: kind, count: items.count,
                    size: items.figure(of: kind, canUseHelper: helper.canAct)
                )
                .tag(kind)
            }
            .listRows()
            if installers.sections.isEmpty, Self.staysAListWithNothingFound(notSearched: installers.notSearched) {
                messageAboveThePlacesNotSearched
                    .listRowSeparator(.hidden)
            }
            if #available(macOS 27, *), !filtered.isEmpty || installers.sections.isEmpty,
               !installers.notSearched.isEmpty {
                Section {
                    ForEach(installers.notSearched, id: \.self) { place in
                        NotSearchedRow(place: place)
                    }
                    .listRows()
                } header: {
                    Text(NotSearched.heading)
                }
            }
        }
        .accessibilityLabel(Text(Tool.installers.title))
        .scanState(
            phase(filtered), scan: installers.scanRun,
            rows: installers.scan?.items.map { AnyHashable($0.id) }
        ) {
            if installers.sections.isEmpty, !installers.unreadable.isEmpty {
                ContentUnavailableView {
                    Label("Not Everything Could Be Read", systemImage: "exclamationmark.triangle")
                } description: {
                    UnreadableFoldersDetail(
                        folders: installers.unreadable, needsFullDiskAccess: installers.needsFullDiskAccess
                    )
                } actions: {
                    EmptyStateActions {
                        UnreadableFoldersActions(
                            folders: installers.unreadable, needsFullDiskAccess: installers.needsFullDiskAccess
                        )
                    }
                }
            } else if installers.sections.isEmpty {
                ContentUnavailableView {
                    Label("Nothing Left Over", systemImage: "checkmark.seal")
                } description: {
                    Text("Peel found no installers, device firmware, unfinished downloads, or downloaded updates of \(Installers.minimumSize.byteCount) or more, and no iPhone or iPad backups.")
                    if !installers.keptElsewhere.isEmpty {
                        Text(keptElsewhere)
                    }
                }
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: installers.searchText)
            }
        } skeleton: {
            SkeletonList {
                SkeletonNotices(rows: SkeletonShapes.part(1, of: .installers, fresh: []))
                if !SkeletonShapes.part(2, of: .installers, fresh: []).isEmpty {
                    Self.keptElsewhereNotice("")
                }
                let kinds = InstallerItem.Kind.allCases
                let fresh = kinds.indices.prefix(5).map { $0 | SkeletonFigure.fresh << 4 }
                ForEach(SkeletonShapes.part(0, of: .installers, fresh: fresh)) { row in
                    let figure = SkeletonFigure.of(row.kind >> 4)
                    SkeletonToolRow(
                        row: row, title: kinds[min(row.kind & 15, kinds.count - 1)].title, figure: figure,
                        hasFigure: figure != nil
                    )
                }
                .listRows()
                NotSearchedSkeleton(places: SkeletonShapes.part(3, of: .installers, fresh: [])) {
                    ToolRow(systemImage: "link") {
                        NotSearched.SkeletonName()
                    } details: {
                        NotSearched.SkeletonDetails()
                    } trailing: {
                        ShowInFinderButton(url: SkeletonWords.folder)
                    }
                }
            }
        }
        .remembersSkeletonShape(of: .installers) {
            installers.scan.map { _ in
                [installers.sections.map { kind in
                    let figure = installers.items(in: kind).figure(of: kind, canUseHelper: helper.canAct)
                    return (InstallerItem.Kind.allCases.firstIndex(of: kind) ?? 0) | SkeletonFigure.kept(figure) << 4
                }] + skeletonNotices
            }
        }
        .columnSearch(
            text: $installers.searchText, prompt: "Search Installers and Backups",
            when: !installers.sections.isEmpty || installers.scan == nil && !installers.scanRun.wasStopped
                && SkeletonShapes.listed(0..<1, of: .installers)
        )
        .navigationTitle(Text(Tool.installers.title))
        .announcesScan(
            installers.isScanning,
            found: installers.summary(canUseHelper: helper.canAct),
            couldNotLook: installers.sections.isEmpty && !installers.unreadable.isEmpty
                ? "Not Everything Could Be Read" : nil,
            wasStopped: installers.scanRun.wasStopped
        )
        .toolbar {
            ToolbarItem {
                SelectOnEveryPage(
                    pages: SelectablePages(filtered.map { kind in
                        (kind.page, installers.shownItems(in: kind).selectableRows(canUseHelper: helper.canAct))
                    }),
                    selection: installers
                ) { page in
                    guard installers.selection == nil, let kind = filtered.first(where: { $0.page == page }) else {
                        return
                    }
                    installers.selection = kind
                }
            }
            ToolbarItem {
                RescanButton(
                    isDisabled: !library.hasLoaded || installers.isRemoving,
                    scan: installers.scanRun
                ) {
                    await installers.refresh(installedApps: library.apps)
                }
            }
        }
        .task(id: library.hasLoaded) {
            guard library.hasLoaded else { return }
            await installers.refreshUnlessScanned(within: InstallerLibrary.scanAgainAfter, installedApps: library.apps)
        }
        .leavesOutWhatLeft { await installers.leaveOutWhatLeft() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard library.hasLoaded else { return }
            Task {
                await installers.refreshUnlessScanned(
                    within: InstallerLibrary.scanAgainAfter, installedApps: library.apps
                )
            }
        }
        .rescanOnExclusionChange("InstallerList") { await installers.refresh(installedApps: library.apps) }
        .rescanAfterPutBack(.installers) { await installers.refresh(installedApps: library.apps) }
    }

    /// Whether a page that found nothing stays a list for the places a link leaves out, which are rows on macOS 27.
    static func staysAListWithNothingFound(notSearched: [LinkedPlace]) -> Bool {
        guard #available(macOS 27, *) else { return false }
        return !notSearched.isEmpty
    }

    /// What a page that found nothing says above the places a link leaves out, on macOS 27: the page's message on
    /// macOS 26 stays as it is written in its scan state.
    @ViewBuilder private var messageAboveThePlacesNotSearched: some View {
        if installers.unreadable.isEmpty {
            ContentUnavailableView {
                Label("Nothing Left Over", systemImage: "checkmark.seal")
            } description: {
                Text("Peel found no installers, device firmware, unfinished downloads, or downloaded updates of \(Installers.minimumSize.byteCount) or more, and no iPhone or iPad backups.")
                Text("Peel did not search the places below, which it reaches through a link.")
            }
        } else {
            ContentUnavailableView {
                Label("Not Everything Could Be Read", systemImage: "exclamationmark.triangle")
            } description: {
                UnreadableFoldersDetail(
                    folders: installers.unreadable, needsFullDiskAccess: installers.needsFullDiskAccess
                )
            } actions: {
                EmptyStateActions {
                    UnreadableFoldersActions(
                        folders: installers.unreadable, needsFullDiskAccess: installers.needsFullDiskAccess
                    )
                }
            }
        }
    }

    /// Why the list leaves out what is in a folder Peel moves from that a link keeps elsewhere.
    private var keptElsewhere: String {
        let folders = RemovalFailureAlert.listedFolders(installers.keptElsewhere.map(\.abbreviatedPath))
        return String(localized: "Peel does not follow a link to a folder kept elsewhere, so it leaves out what is in \(folders).")
    }

    private static func keptElsewhereNotice(_ folders: String) -> some View {
        Notice(title: Text("Kept elsewhere"), detail: Text(folders), kind: .note, systemImage: "link") {}
            .padding(.vertical, 6)
            .listRowSeparator(.hidden)
    }

    /// Beside the kinds, for the skeleton: the notices on folders Peel did not read, and the folders kept elsewhere,
    /// which macOS 26 says in a notice and macOS 27 lists at the end.
    private var skeletonNotices: [[Int]] {
        guard !installers.sections.isEmpty else { return [] }
        let unread = SkeletonNotice.kinds(
            unread: installers.unreadable, needsFullDiskAccess: installers.needsFullDiskAccess,
            crowded: installers.crowded.count
        )
        guard #available(macOS 27, *) else { return [unread, installers.keptElsewhere.isEmpty ? [] : [0]] }
        return [unread, []] + SkeletonShapes.counted([installers.notSearched.count])
    }

    private func phase(_ filtered: [InstallerItem.Kind]) -> ScanPhase {
        if installers.scan == nil { return installers.scanRun.wasStopped ? .stopped : .scanning(.walk) }
        if installers.sections.isEmpty, Self.staysAListWithNothingFound(notSearched: installers.notSearched) {
            return .content
        }
        if installers.sections.isEmpty { return .message }
        if !installers.sections.isEmpty, filtered.isEmpty { return .message }
        return .content
    }
}

private struct SectionRow: View {
    let kind: InstallerItem.Kind
    let count: Int
    let size: SizeTotal?

    var body: some View {
        ToolRow(systemImage: kind.systemImage) {
            Text(kind.title)
                .lineLimit(2)
        } details: {
            Text("^[\(count) item](inflect: true)")
        } trailing: {
            if let size {
                Text(size.text)
                    .rowFigure()
            }
        }
    }
}
