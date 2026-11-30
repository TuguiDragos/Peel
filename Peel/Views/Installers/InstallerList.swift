import AppKit
import PeelCore
import SwiftUI

struct InstallerList: View {
    @Environment(AppLibrary.self) private var library
    @Environment(InstallerLibrary.self) private var installers
    @Environment(HelperModel.self) private var helper
    @State private var isRescanning = false

    /// The kinds to list. During a search, a kind is kept when its title or any of its items matches.
    private var listed: [InstallerItem.Kind] {
        installers.sections.filter { !installers.shownItems(in: $0).isEmpty }
    }

    var body: some View {
        @Bindable var installers = installers
        let filtered = listed

        List(selection: $installers.selection) {
            UnreadableFoldersNotice(
                folders: installers.unreadable, needsFullDiskAccess: installers.needsFullDiskAccess
            )
            SkippedFolderNotices(crowded: installers.crowded, cutShort: [], subject: .files)
            if !installers.keptElsewhere.isEmpty {
                Notice(title: Text("Kept elsewhere"), detail: Text(keptElsewhere), kind: .note, systemImage: "link") {}
                    .padding(.vertical, 6)
                    .listRowSeparator(.hidden)
            }
            ForEach(filtered, id: \.self) { kind in
                let items = installers.shownItems(in: kind)
                SectionRow(
                    kind: kind, count: items.count,
                    size: items.shownTotal(of: kind, canUseHelper: helper.canAct)
                )
                .tag(kind)
            }
            .listRows()
        }
        .accessibilityLabel(Text(Tool.installers.title))
        .columnSearch(
            text: $installers.searchText, prompt: "Search Installers and Backups", when: !installers.sections.isEmpty
        )
        .scanState(phase(filtered), isRescanning: isRescanning, scan: installers.scanRun) {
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
        }
        .fadesInColumn(whenRowsChange: installers.scan?.items.map(\.id))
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
                    isRunning: $isRescanning,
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
        .leavesOutWhatLeft { installers.leaveOutWhatLeft() }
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

    /// Why the list leaves out what is in a folder Peel moves from that a link keeps elsewhere.
    private var keptElsewhere: String {
        let folders = RemovalFailureAlert.listedFolders(installers.keptElsewhere.map(\.abbreviatedPath))
        return String(localized: "Peel does not follow a link to a folder kept elsewhere, so it leaves out what is in \(folders).")
    }

    private func phase(_ filtered: [InstallerItem.Kind]) -> ScanPhase {
        if installers.scan == nil { return installers.scanRun.wasStopped ? .stopped : .scanning(.walk) }
        if installers.sections.isEmpty { return .message }
        if !installers.sections.isEmpty, filtered.isEmpty { return .message }
        return .content
    }
}

private struct SectionRow: View {
    let kind: InstallerItem.Kind
    let count: Int
    let size: SizeTotal

    var body: some View {
        ToolRow(systemImage: kind.systemImage) {
            Text(kind.title)
                .lineLimit(2)
        } details: {
            Text("^[\(count) item](inflect: true)")
        } trailing: {
            Text(size.text)
                .rowFigure()
        }
    }
}
