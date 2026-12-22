import PeelCore
import SwiftUI

/// The list of a tool, in the middle column of the window. A view of its own, so a change in the model of a tool never
/// builds the whole window again.
struct ToolList: View {
    let tool: Tool
    @Binding var searchText: String
    @Environment(AppLibrary.self) private var library

    var body: some View {
        switch tool {
        // These are shown as whole pages, never as a column.
        case .home, .tweaks, .terminal, .cloud:
            EmptyView()
        case .applications:
            AppList(searchText: searchText)
                .columnSearch(
                    text: $searchText, prompt: "Search Applications",
                    when: !library.apps.isEmpty || !library.hasLoaded && !library.scanRun.wasStopped
                        && SkeletonShapes.listed(0..<2, of: .applications)
                )
                .listColumn()
        case .orphans:
            OrphanList()
                .listColumn()
        case .developer:
            DeveloperList()
                .listColumn()
        case .projects:
            ProjectList()
                .listColumn()
        case .installers:
            InstallerList()
                .listColumn()
        case .duplicates:
            DuplicateList()
                .listColumn()
        case .fileSearch:
            FileSearchList()
                .listColumn()
        case .backgroundItems:
            BackgroundItemList()
                .listColumn()
        case .packages:
            PackageList()
                .listColumn()
        case .extensions:
            ExtensionList()
                .listColumn()
        case .plugins:
            PluginList()
                .listColumn()
        case .homebrew:
            HomebrewList()
                .listColumn()
        case .space:
            SpaceList()
                .listColumn()
        case .intel:
            IntelList()
                .listColumn()
        case .history:
            HistoryList()
                .listColumn()
        }
    }
}
