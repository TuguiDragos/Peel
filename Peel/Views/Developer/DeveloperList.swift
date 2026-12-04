import PeelCore
import SwiftUI

struct DeveloperList: View {
    @Environment(DeveloperLibrary.self) private var developer
    @State private var isRescanning = false
    @State private var searchText = ""

    private var listed: [DeveloperEnvironment] {
        developer.environments(matching: searchText)
    }

    var body: some View {
        @Bindable var developer = developer

        List(selection: $developer.selection) {
            ForEach(listed) { environment in
                DeveloperRow(environment: environment)
            }
            .listRows()
        }
        .accessibilityLabel(Text(Tool.developer.title))
        .scanState(
            phase, isRescanning: isRescanning, scan: developer.scanRun,
            rows: developer.environments?.map { AnyHashable($0.id) }
        ) {
            if developer.environments?.isEmpty == true {
                ContentUnavailableView(
                    "No Developer Caches",
                    systemImage: "hammer",
                    description: Text("Caches of developer tools, browsers, and apps built on Electron appear here.")
                )
            } else if listed.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        } skeleton: {
            SkeletonList {
                ForEach(SkeletonShapes.part(0, of: .developer, fresh: Array(repeating: 1, count: 12))) { row in
                    SkeletonToolRow(row: row, hasFigure: row.kind == 1)
                }
                .listRows()
            }
        }
        // A row with no figure is a tool whose caches are kept elsewhere.
        .remembersSkeletonShape(of: .developer) {
            developer.environments.map { [$0.prefix(SkeletonShapes.most).map { $0.locations.isEmpty ? 0 : 1 }] }
        }
        .columnSearch(
            text: $searchText, prompt: "Search Developer Caches",
            when: developer.environments?.isEmpty == false
                || isFirstScan && SkeletonShapes.listed(0..<1, of: .developer)
        )
        .navigationTitle(Text(Tool.developer.title))
        .announcesScan(developer.isScanning, found: developer.summary, wasStopped: developer.scanRun.wasStopped)
        .toolbar {
            ToolbarItem {
                SelectOnEveryPage(
                    pages: SelectablePages(listed.map { ($0.page, $0.selectableRows) }),
                    selection: developer
                ) { page in
                    guard developer.selection == nil, let environment = listed.first(where: { $0.page == page }) else {
                        return
                    }
                    developer.selection = environment.id
                }
            }
            ToolbarItem {
                RescanButton(isRunning: $isRescanning, isDisabled: developer.isRemoving, scan: developer.scanRun) {
                    await developer.refresh()
                }
            }
        }
        .task {
            guard developer.environments == nil, !developer.scanRun.isWaitedFor, !developer.scanRun.wasStopped else {
                return
            }
            await developer.refresh()
        }
        .rescanOnExclusionChange("DeveloperList") { await developer.refresh() }
        .rescanAfterPutBack(.developer) { await developer.refresh() }
    }

    /// While the page's first scan runs and hasn't been stopped.
    private var isFirstScan: Bool {
        developer.environments == nil && !developer.scanRun.wasStopped
    }

    private var phase: ScanPhase {
        if developer.environments == nil { return developer.scanRun.wasStopped ? .stopped : .scanning(.walk) }
        return listed.isEmpty ? .message : .content
    }
}

private struct DeveloperRow: View {
    let environment: DeveloperEnvironment

    var body: some View {
        ToolRow(systemImage: environment.systemImage) {
            Text(verbatim: environment.name)
                .lineLimit(1)
        } details: {
            if environment.locations.isEmpty {
                Text("Kept elsewhere")
            } else {
                Text("^[\(environment.locations.count) item](inflect: true)")
            }
        } trailing: {
            if !environment.locations.isEmpty {
                Text(environment.total.text)
                    .rowFigure()
            }
        }
    }
}
