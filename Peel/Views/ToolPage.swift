import PeelCore
import SwiftUI

/// The page beside the list of a tool: what is chosen there, or what the tool is for while nothing is.
struct ToolPage: View {
    let tool: Tool
    @Environment(AppLibrary.self) private var library
    @Environment(OrphanLibrary.self) private var orphans
    @Environment(ProjectLibrary.self) private var projects
    @Environment(InstallerLibrary.self) private var installers
    @Environment(ExtensionLibrary.self) private var extensions
    @Environment(BackgroundItemLibrary.self) private var backgroundItems
    @Environment(PackageLibrary.self) private var packages
    @Environment(DeveloperLibrary.self) private var developer
    @Environment(DuplicateLibrary.self) private var duplicates
    @Environment(FileSearchLibrary.self) private var fileSearch
    @Environment(PluginLibrary.self) private var plugins
    @Environment(HomebrewLibrary.self) private var homebrew
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(HelperModel.self) private var helper
    @Environment(IntelLibrary.self) private var intel
    @Environment(SpaceLibrary.self) private var space

    var body: some View {
        switch tool {
        case .home, .tweaks, .terminal, .cloud: EmptyView()
        case .applications: applicationDetail
        case .orphans: orphanDetail
        case .developer: developerDetail
        case .projects: projectDetail
        case .installers: installerDetail
        case .duplicates: duplicateDetail
        case .fileSearch: fileSearchDetail
        case .backgroundItems: backgroundItemDetail
        case .packages: packageDetail
        case .extensions: extensionDetail
        case .plugins: pluginDetail
        case .homebrew: homebrewDetail
        case .space: spaceDetail
        case .intel: intelDetail
        case .history: historyDetail
        }
    }

    private var duplicateDetail: some View {
        PageOfChoice(duplicates.selection) { row in
            if let group = duplicates.folderGroup(of: row) {
                DuplicateFolderGroupView(group: group)
                    .id(group.id)
            } else if let group = duplicates.group(of: row) {
                DuplicateGroupView(group: group)
                    .id(group.id)
            } else if let scan = duplicates.scan, !(scan.groups.isEmpty && scan.folderGroups.isEmpty) {
                DuplicateSummaryView(scan: scan)
            } else {
                DetailPlaceholder(
                    title: Tool.duplicates.title, systemImage: Tool.duplicates.systemImage, description: nil
                )
            }
        }
    }

    private var fileSearchDetail: some View {
        PageOfChoice(fileSearch.chosen) { url in
            if let file = fileSearch.file(at: url) {
                FileSearchFileView(file: file)
                    .id(file.id)
            } else {
                DetailPlaceholder(
                    tool: .fileSearch, summary: fileSearch.summary, wait: fileSearch.scanRun.wait,
                    instruction: "Choose a file to see where it is."
                )
            }
        }
    }

    private var spaceDetail: some View {
        PageOfChoice(space.selection) { id in
            if let item = space.item(id) {
                SpaceDetailView(item: item)
                    .id(item.id)
            } else {
                DetailPlaceholder(
                    tool: .space, summary: space.summary, wait: space.scanRun.wait,
                    instruction: "Choose an item to see what it is and whether you can free it."
                )
            }
        }
    }

    private var intelDetail: some View {
        PageOfChoice(intel.selection) { id in
            if let finding = intel.finding(id) {
                IntelDetailView(finding: finding)
                    .id(finding.id)
            } else {
                // Two literals, so the string catalog finds both.
                let instruction: LocalizedStringResource = HostArchitecture.isAppleSilicon
                    ? "Choose an item to see why it still needs Rosetta."
                    : "Choose an item to see why it would need Rosetta on an Apple silicon Mac."
                DetailPlaceholder(
                    tool: .intel, summary: intel.summary, wait: intel.scanRun.wait,
                    instruction: instruction
                )
            }
        }
    }

    private var historyDetail: some View {
        PageOfChoice(history.selection) { id in
            if let batch = history.batch(id) {
                HistoryDetailView(batch: batch)
                    .id(batch.id)
            } else if let refusals = history.refusals(id) {
                RefusalDetailView(batch: refusals)
                    .id(refusals.id)
            } else if let deletion = history.homebrewDeletion(id) {
                HomebrewDeletionDetailView(entry: deletion)
                    .id(deletion.id)
            } else {
                DetailPlaceholder(
                    tool: .history, summary: history.summary, wait: history.wait,
                    instruction: "Choose a removal to put any of it back."
                )
            }
        }
    }

    private var homebrewDetail: some View {
        PageOfChoice(homebrew.selection) { row in
            if homebrew.progress != nil {
                HomebrewProgressView()
            } else if let package = homebrew.package(of: row) {
                HomebrewDetailView(package: package)
                    .id(package.id)
            } else {
                DetailPlaceholder(
                    tool: .homebrew, summary: homebrew.summary, wait: homebrew.scanRun.wait,
                    instruction: "Choose a package to see its details."
                )
            }
        }
    }

    private var pluginDetail: some View {
        PageOfChoice(plugins.selection) { id in
            if let plugin = plugins.plugin(id) {
                PluginDetailView(plugin: plugin)
                    .id(plugin.id)
            } else {
                DetailPlaceholder(
                    tool: .plugins, summary: plugins.summary, wait: plugins.scanRun.wait,
                    instruction: "Choose a plug-in to see its details."
                )
            }
        }
    }

    private var developerDetail: some View {
        PageOfChoice(developer.selection) { id in
            if let environment = developer.environment(id) {
                DeveloperDetailView(environment: environment)
                    .id(environment.id)
            } else {
                DetailPlaceholder(
                    tool: .developer, summary: developer.summary, wait: developer.scanRun.wait,
                    instruction: "Choose a tool or an app to see its caches."
                )
            }
        }
    }

    private var packageDetail: some View {
        PageOfChoice(packages.selection) { id in
            if let receipt = packages.receipt(id) {
                PackageDetailView(receipt: receipt)
                    .id(receipt.id)
            } else {
                DetailPlaceholder(
                    tool: .packages, summary: packages.summary, wait: packages.scanRun.wait,
                    instruction: "Choose a package to see what it installed. macOS keeps a receipt of the files each package put in place, and forgetting one moves only that receipt to the Trash."
                )
            }
        }
    }

    private var backgroundItemDetail: some View {
        PageOfChoice(backgroundItems.selection) { id in
            if let item = backgroundItems.item(id) {
                BackgroundItemDetailView(item: item)
                    .id(item.id)
            } else {
                DetailPlaceholder(
                    tool: .backgroundItems, summary: backgroundItems.summary, wait: backgroundItems.scanRun.wait,
                    instruction: "Choose an item to see what it runs and control it."
                )
            }
        }
    }

    private var extensionDetail: some View {
        PageOfChoice(extensions.selection) { id in
            if let item = extensions.item(id) {
                ExtensionDetailView(item: item)
                    .id(item.id)
            } else {
                DetailPlaceholder(
                    tool: .extensions, summary: extensions.summary, wait: extensions.scanRun.wait,
                    instruction: "Choose an extension to see what it plugs into and where it came from."
                )
            }
        }
    }

    private var installerDetail: some View {
        PageOfChoice(installers.selection) { kind in
            if let kind {
                InstallerDetailView(kind: kind)
                    .id(kind)
            } else {
                DetailPlaceholder(
                    tool: .installers, summary: installers.summary(canUseHelper: helper.canAct),
                    wait: installers.scanRun.wait,
                    instruction: "Choose a kind to see what is in it."
                )
            }
        }
    }

    private var projectDetail: some View {
        PageOfChoice(projects.selection) { project in
            if let group = projects.group(of: project) {
                ProjectDetailView(group: group)
                    .id(group.id)
            } else {
                DetailPlaceholder(
                    tool: .projects, summary: projects.summary, wait: projects.scanRun.wait,
                    instruction: "Choose a project to see what its builds left behind."
                )
            }
        }
    }

    private var orphanDetail: some View {
        PageOfChoice(orphans.selection) { page in
            if page == .forAnAdministrator, let items = orphans.scan?.forAnAdministrator, !items.isEmpty {
                AdministratorItemsView(items: items)
                    .edgeBar(.bottom) { OrphanSelectionBar() }
            } else if let group = orphans.group(of: page) {
                OrphanDetailView(group: group)
                    .id(group.id)
            } else {
                DetailPlaceholder(
                    tool: .orphans, summary: orphans.summary(canUseHelper: helper.canAct), wait: orphans.scanRun.wait,
                    instruction: "Choose a group to see the files it contains."
                )
                .edgeBar(.bottom) { OrphanSelectionBar() }
            }
        }
    }

    /// What makes a page a new page: where the app is, and which build of it is there.
    struct AppPage: Hashable {
        let path: String
        let build: InstalledApp.Build
    }

    static func page(of app: InstalledApp) -> AppPage {
        AppPage(path: app.id.path(percentEncoded: false), build: app.build)
    }

    private var applicationDetail: some View {
        PageOfChoice(library.shown) { shown in
            let apps = library.apps(shown)
            if let app = apps.first, apps.count == 1 {
                // Keyed to the build, not only to the path: a page keeps the app it was made with, so after an
                // upgrade made elsewhere it would show the old version, and Rescan would ask about that one.
                AppDetailView(app: app, choicesByHand: library.choicesByHand)
                    .id(Self.page(of: app))
            } else if !apps.isEmpty {
                MultipleAppsView(apps: apps, choicesByHand: library.choicesByHand)
                    .id(apps.map(Self.page))
            } else {
                DetailPlaceholder(
                    tool: .applications, summary: library.summary, wait: library.scanRun.wait,
                    instruction: "Choose an app to see what it leaves behind."
                )
                .overlay(alignment: .bottom) { MovedUnaskedBar() }
            }
        }
    }
}
