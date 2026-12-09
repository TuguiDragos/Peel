import PeelCore
import SwiftUI

struct PluginList: View {
    @Environment(PluginLibrary.self) private var plugins
    @State private var searchText = ""
    @State private var isRescanning = false

    var body: some View {
        @Bindable var plugins = plugins
        let filtered = filteredPlugins
        let byCategory = Dictionary(grouping: filtered, by: \.category)
        let unreadAbove = plugins.plugins?.isEmpty == false && !plugins.unreadable.isEmpty
        let firstCategory = Plugin.Category.allCases.first { byCategory[$0] != nil }
        let forAllUsers = Plugin.sayingForAllUsers(plugins.plugins ?? [])

        List(selection: $plugins.selection) {
            if plugins.plugins?.isEmpty == false {
                UnreadableFoldersNotice(folders: plugins.unreadable, needsFullDiskAccess: plugins.needsFullDiskAccess)
            }
            ForEach(Plugin.Category.allCases, id: \.self) { category in
                if let items = byCategory[category] {
                    Section {
                        SectionRows(data: items, opensTheList: !unreadAbove && category == firstCategory) { plugin in
                            PluginRowLayout {
                                AppIcon(url: plugin.url)
                            } name: {
                                Text(verbatim: plugin.name)
                            } details: {
                                let details = plugin.details(forAllUsers: forAllUsers)
                                if !details.isEmpty {
                                    Text(verbatim: details.joined(separator: " · "))
                                }
                            } size: {
                                Text(plugin.size.byteCount)
                            }
                            .contextMenu {
                                ItemMenu(url: plugin.url)
                            }
                        }
                    } header: {
                        Text(category.title)
                    }
                }
            }
        }
        .accessibilityLabel(Text(Tool.plugins.title))
        .scrollBarBelowSectionHeaders(plugins.plugins?.isEmpty == false)
        .scanState(
            phase(filtered), isRescanning: isRescanning, scan: plugins.scanRun,
            rows: plugins.plugins?.map { AnyHashable($0.id) }
        ) {
            if plugins.plugins?.isEmpty == true, !plugins.unreadable.isEmpty {
                ContentUnavailableView {
                    Label("Not Everything Could Be Read", systemImage: "exclamationmark.triangle")
                } description: {
                    UnreadableFoldersDetail(
                        folders: plugins.unreadable,
                        needsFullDiskAccess: plugins.needsFullDiskAccess,
                        saying: Text("No plug-ins were found, but Peel did not read ^[\(plugins.unreadable.count) folder](inflect: true), so there may be some there.")
                    )
                } actions: {
                    EmptyStateActions {
                        UnreadableFoldersActions(
                            folders: plugins.unreadable,
                            needsFullDiskAccess: plugins.needsFullDiskAccess
                        )
                    }
                }
            } else if plugins.plugins?.isEmpty == true {
                ContentUnavailableView(
                    "No Plug-ins",
                    systemImage: "powerplug",
                    description: Text("Plug-ins that apps install on this Mac appear here.")
                )
            } else {
                ContentUnavailableView.search(text: searchText)
            }
        } skeleton: {
            PluginSkeleton()
        }
        .remembersSkeletonShape(of: .plugins) {
            plugins.plugins.map {
                PluginSkeleton.shape(
                    of: $0, unread: plugins.unreadable, needsFullDiskAccess: plugins.needsFullDiskAccess
                )
            }
        }
        .columnSearch(
            text: $searchText, prompt: "Search Plug-ins",
            when: plugins.plugins?.isEmpty == false || plugins.plugins == nil && !plugins.scanRun.wasStopped
                && SkeletonShapes.listed(0..<Plugin.Category.allCases.count, of: .plugins)
        )
        .navigationTitle(Text(Tool.plugins.title))
        .announcesScan(
            plugins.isScanning,
            found: plugins.summary,
            couldNotLook: plugins.plugins?.isEmpty == true && !plugins.unreadable.isEmpty
                ? "Not Everything Could Be Read" : nil,
            wasStopped: plugins.scanRun.wasStopped
        )
        .toolbar {
            ToolbarItem {
                RescanButton(isRunning: $isRescanning, isDisabled: plugins.isRemoving, scan: plugins.scanRun) {
                    await plugins.refresh()
                }
            }
        }
        .task {
            guard plugins.plugins == nil, !plugins.scanRun.isWaitedFor, !plugins.scanRun.wasStopped else { return }
            await plugins.refresh()
        }
        .leavesOutWhatLeft { await plugins.leaveOutWhatLeft() }
        .rescanOnExclusionChange("PluginList") { await plugins.refresh() }
        .rescanAfterPutBack(.plugins) { await plugins.refresh() }
    }

    private func phase(_ filtered: [Plugin]) -> ScanPhase {
        if plugins.plugins == nil { return plugins.scanRun.wasStopped ? .stopped : .scanning(.walk) }
        if plugins.plugins?.isEmpty == true { return .message }
        if filtered.isEmpty, !searchText.isEmpty { return .message }
        return .content
    }

    private var filteredPlugins: [Plugin] {
        let all = plugins.plugins ?? []
        guard !searchText.isEmpty else { return all }
        return all.filter { $0.matches(searchText) }
    }
}

extension Plugin {
    /// Whether a search for `text` finds it: by its name, by its file's name, which Finder shows, or by its identifier.
    func matches(_ text: String) -> Bool {
        [name, url.deletingPathExtension().lastPathComponent, bundleIdentifier].contains {
            $0.map { SearchText.matches($0, text) } == true
        }
    }

    /// What its row says under its name: the version, then All users or Mail's copy for a plug-in whose row would
    /// otherwise read like another's.
    func details(forAllUsers: Set<Plugin.ID>) -> [String] {
        [
            version,
            forAllUsers.contains(id) ? String(localized: "All users") : nil,
            isMailsCopy ? String(localized: "Copy kept by Mail") : nil,
        ].compactMap(\.self)
    }

    /// The copies for all users of the plug-ins installed in both Libraries, whose rows would otherwise read alike.
    static func sayingForAllUsers(_ plugins: [Plugin]) -> Set<Plugin.ID> {
        let sameName = Dictionary(grouping: plugins) { "\($0.category.rawValue)/\($0.name)" }.values
        return Set(sameName.filter { copies in copies.contains { !$0.isInstalledForAllUsers } }
            .flatMap { copies in copies.filter(\.isInstalledForAllUsers).map(\.id) })
    }
}

extension Plugin.Category {
    var title: LocalizedStringResource {
        switch self {
        case .audioUnits: "Audio Units"
        case .audioDrivers: "Audio Drivers"
        case .vst: "VST Plug-ins"
        case .vst3: "VST3 Plug-ins"
        case .clap: "CLAP Plug-ins"
        case .midiDrivers: "MIDI Drivers"
        case .cameraPlugIns: "Camera Plug-ins"
        case .internetPlugIns: "Internet Plug-ins"
        case .preferencePanes: "Preference Panes"
        case .quickLook: "Quick Look Plug-ins"
        case .screenSavers: "Screen Savers"
        case .spotlight: "Spotlight Importers"
        case .services: "Services"
        case .inputMethods: "Input Methods"
        case .colorPickers: "Color Pickers"
        case .contextualMenuItems: "Contextual Menu Items"
        case .mailBundles: "Mail Plug-ins"
        case .aax: "AAX Plug-ins"
        case .mas: "MAS Plug-ins"
        case .imageUnits: "Image Units"
        case .dictionaries: "Dictionaries"
        case .automatorActions: "Automator Actions"
        case .contactsPlugIns: "Contacts Plug-ins"
        }
    }
}

/// How a plug-in's row is laid out, for a plug-in and for its skeleton alike.
private struct PluginRowLayout<Icon: View, Name: View, Details: View, Size: View>: View {
    @ViewBuilder let icon: Icon
    @ViewBuilder let name: Name
    @ViewBuilder let details: Details
    @ViewBuilder let size: Size

    var body: some View {
        HStack(spacing: 10) {
            icon
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 1) {
                name
                    .lineLimit(1)
                details
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            size
                .rowFigure()
        }
        .padding(.vertical, 2)
    }
}

/// Plug-ins while its first scan runs: a section for each kind it listed last time, each row with its details where
/// it had them.
private struct PluginSkeleton: View {
    var body: some View {
        let categories = Plugin.Category.allCases
        let parts = categories.indices.map {
            SkeletonShapes.part($0, of: .plugins, fresh: $0 == 0 ? Array(repeating: 1, count: 12) : [])
        }
        let first = parts.firstIndex { !$0.isEmpty }
        let notices = SkeletonShapes.part(categories.count, of: .plugins, fresh: [])
        SkeletonList {
            SkeletonNotices(rows: notices)
            ForEach(categories.indices, id: \.self) { index in
                if !parts[index].isEmpty {
                    Section {
                        SectionRows(data: parts[index], opensTheList: index == first && notices.isEmpty) { row in
                            PluginRowLayout {
                                SkeletonIcon(size: 24)
                            } name: {
                                SkeletonText(SkeletonWords.name(row.id))
                            } details: {
                                if row.kind == 1 {
                                    SkeletonText(SkeletonWords.caption(row.id))
                                }
                            } size: {
                                SkeletonText(SkeletonWords.size(row.id))
                            }
                        }
                    } header: {
                        SkeletonText(String(localized: categories[index].title))
                    }
                }
            }
        }
        .scrollBarBelowSectionHeaders(true)
    }

    /// The page's shape: for each kind, whether each of its plug-ins has details under its name, and the notice about
    /// the folders Peel did not read over them.
    static func shape(of plugins: [Plugin], unread: [URL], needsFullDiskAccess: Bool) -> [[Int]] {
        let forAllUsers = Plugin.sayingForAllUsers(plugins)
        let notices = plugins.isEmpty || unread.isEmpty
            ? [] : [SkeletonNotice.kind(buttons: needsFullDiskAccess ? 2 : 1, isPadded: true)]
        return Plugin.Category.allCases.map { category in
            plugins.filter { $0.category == category }.map { $0.details(forAllUsers: forAllUsers).isEmpty ? 0 : 1 }
        } + [notices]
    }
}
