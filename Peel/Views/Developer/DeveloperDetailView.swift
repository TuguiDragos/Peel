import PeelCore
import SwiftUI

struct DeveloperDetailView: View {
    @Environment(DeveloperLibrary.self) private var developer
    @Environment(SelectionCarrier.self) private var carrier
    @Environment(HomeModel.self) private var home
    let environment: DeveloperEnvironment

    static let keptNote: LocalizedStringResource = "Peel does not select these for you, and Select Recommended leaves them out: each row says why. You can still select them yourself."

    static func modelsNote(_ tool: String) -> LocalizedStringResource {
        "To remove one model, use the commands of \(tool) in Terminal. They delete for good, without the Trash, and Peel never runs them."
    }

    static func cacheNote(_ tool: String) -> LocalizedStringResource {
        "To clean the cache of \(tool), use its commands in Terminal. They delete for good, without the Trash, and Peel never runs them."
    }

    static func keptElsewhereNote(_ folders: String) -> LocalizedStringResource {
        "Peel leaves out \(folders). It does not follow a link to a folder kept elsewhere."
    }

    var body: some View {
        CheckboxList(environment.selectableRows, selection: developer) {
            Self.header(of: environment)
                .listRowSeparator(.hidden)
            RemovalsHeldBanner()

            if !environment.locations.isEmpty {
                folders
            }
            if !environment.modelCommands.isEmpty {
                Section {
                    CopyableLines(
                        caption: Text(Self.modelsNote(environment.name)),
                        lines: environment.modelCommands
                    )
                }
            }
            if !environment.cacheCommands.isEmpty {
                Section {
                    CopyableLines(caption: Text(Self.cacheNote(environment.name)), lines: environment.cacheCommands)
                }
            }
        }
        .accessibilityLabel(Text(verbatim: environment.name))
        .scrollBarBelowSectionHeaders()
        .dimmed(whileRescanning: developer.scanRun)
        .edgeBar(.bottom) {
            if !environment.selectableRows.selectable.isEmpty || carrier.movesSomething(from: environment.page) {
                RemovalBar(
                    page: environment.page,
                    isScanning: developer.isScanning,
                    scan: developer.scanRun
                )
            }
        }
        .fadesInColumn(whenRowsChange: environment.locations.map(\.id))
        .navigationTitle(environment.name)
        .toolbar(removing: .title)
    }

    private var folders: some View {
        Section {
            ForEach(Array(environment.locations.enumerated()), id: \.element.id) { index, location in
                RemovalRow(
                    url: location.url,
                    icon: .symbol(location.kind.symbolName),
                    detail: detail(for: location),
                    warning: warning(for: location),
                    lastWritten: location.lastWritten,
                    size: location.size ?? 0,
                    isMeasured: location.size != nil,
                    isLeftAlone: location.heldBack?.cannotBeMoved == true,
                    isFirst: index == 0,
                    selection: developer, isSelected: developer.isSelected(location.url)
                )
            }
            .listRowSeparator(.hidden)
        } header: {
            SectionHeaderLine {
                Text(Self.rowsTitle(of: environment.locations))
            } actions: {
                SelectMenu(
                    list: environment.selectableRows,
                    place: Text(verbatim: environment.name),
                    selection: developer
                )
            }
        }
    }

    /// The title over an environment's rows, by what they are.
    static func rowsTitle(of locations: [DeveloperEnvironment.Location]) -> LocalizedStringResource {
        switch (locations.contains(where: \.isAFile), locations.contains { !$0.isAFile }) {
        case (true, false): "Files"
        case (true, true): "Files and Folders"
        default: "Folders"
        }
    }

    /// The head of an environment's page: its name with the count of its rows beside it, and what they hold.
    static func header(of environment: DeveloperEnvironment) -> some View {
        let keptByDefault = environment.locations.count { !$0.isRecommended }
        let onlyFiles = !environment.locations.isEmpty && environment.locations.allSatisfy(\.isAFile)
        return PageHeader(systemImage: environment.systemImage) {
            TitleWithCount(
                count: environment.locations.isEmpty ? nil : environment.locations.count,
                systemImage: onlyFiles ? "doc" : "folder"
            ) {
                Text(verbatim: environment.name)
                    .pageTitle()
            }
        } details: {
            if !environment.keptElsewhere.isEmpty || keptByDefault > 0 {
                FlowLayout {
                    if !environment.keptElsewhere.isEmpty {
                        NoteBadge(
                            title: Text("Kept elsewhere"), systemImage: "link",
                            name: String(localized: "Kept elsewhere"),
                            detail: Text(
                                Self.keptElsewhereNote(
                                    RemovalFailureAlert.listedFolders(environment.keptElsewhere.map(\.abbreviatedPath))
                                )
                            )
                        )
                    }
                    if keptByDefault > 0 {
                        NoteBadge(
                            title: Text("\(keptByDefault) kept"), systemImage: "hand.raised",
                            name: String(localized: "\(keptByDefault) kept"),
                            detail: Text(Self.keptNote)
                        )
                    }
                }
            }
        } trailing: {
            if !environment.locations.isEmpty {
                TotalLabel(total: environment.total, caption: Text("in here"))
            }
        }
    }

    private func detail(for location: DeveloperEnvironment.Location) -> LocalizedStringResource {
        if let workspace = location.workspace { return "Build data for \(workspace.name), made again when you build" }
        if let project = location.project { return "Kept for \(project), a project no longer on this Mac" }
        guard let version = location.archive?.label else { return location.kind.title }
        return "Version \(version), needed to read its crash reports"
    }

    private func warning(for location: DeveloperEnvironment.Location) -> String? {
        switch location.keptBecause {
        case nil, .keptByDefault:
            return nil
        case .heldBack(let heldBack):
            return String(localized: heldBack.explanation(
                mayNeedFullDiskAccess: home.fullDiskAccessMayBeMissing, keptInStepBy: location.syncedBy
            ))
        case .notTheTools:
            return String(localized: "Not selected: nothing shows that \(environment.name) made this folder.")
        case .workspaceMayBeInUse(let lastUsed):
            let name = location.workspace?.name ?? ""
            return lastUsed == nil
                ? String(localized: "Not selected: Xcode didn’t record when \(name) was last opened, so its build data may still be needed.")
                : String(localized: "Not selected: \(name) was opened in the last week, so its build data may be needed again soon.")
        }
    }
}

extension DeveloperEnvironment.ContentKind {
    var title: LocalizedStringResource {
        switch self {
        case .buildData: "Build data, made again when you build"
        case .downloads: "Packages, downloaded again when needed"
        case .cache: "Cache, made again as you use the tool"
        case .logs: "Logs of what the tool did, which nothing makes again"
        case .deviceSupport: "Symbols from your devices, needed to read their crash reports"
        case .archives: "App archives, needed to read crash reports"
        case .models: "Model weights or datasets: a long download to get back, and only here when you made or imported them"
        case .environments: "Installed packages, put back by installing them again"
        case .keptDownloads: "Downloads kept so you can install them again"
        case .projectState: "An editor’s state for a project that is gone, its chat history included"
        }
    }

    var symbolName: String {
        switch self {
        case .buildData: "hammer"
        case .downloads: "arrow.down.circle"
        case .cache: "archivebox"
        case .logs: "doc.text"
        case .deviceSupport: "iphone"
        case .archives: "archivebox.fill"
        case .models: "brain"
        case .environments: "shippingbox.and.arrow.backward"
        case .keptDownloads: "tray.and.arrow.down"
        case .projectState: "folder.badge.questionmark"
        }
    }
}
