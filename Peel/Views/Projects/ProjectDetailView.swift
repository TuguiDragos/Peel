import PeelCore
import SwiftUI

struct ProjectDetailView: View {
    static let buildLeftNote: LocalizedStringResource = "What a build makes again, and what it installed. Nothing is selected for you; Select Recommended selects what Peel is sure about."
    static let backupsNote: LocalizedStringResource = "Backups skip the folders listed here, such as node_modules and Pods, and keep the project. Installed packages, folders with a generic name, and folders Peel does not select stay in backups. A folder a build makes again comes back without the mark."
    static let noMarksOnThisDisk: LocalizedStringResource = "On this disk, macOS would keep each mark in a ._ file beside its folder, so Peel does not mark them."

    @Environment(ProjectLibrary.self) private var projects
    @Environment(HomeModel.self) private var home
    let group: ProjectGroup

    fileprivate enum Row: Hashable {
        case artifact(URL), backups
    }

    var body: some View {
        CheckboxList(rows: group.artifacts.map(\.row) + [.backups], press: press) {
            header
                .listRowSeparator(.hidden)
            RemovalsHeldBanner()

            Section {
                ForEach(Array(group.artifacts.enumerated()), id: \.element.row) { index, artifact in
                    RemovalRow(
                        url: artifact.url,
                        icon: .symbol("shippingbox"),
                        detail: detail(for: artifact),
                        warning: warning(for: artifact),
                        size: artifact.size ?? 0,
                        isMeasured: artifact.size != nil,
                        isLeftAlone: artifact.heldBack?.cannotBeMoved == true,
                        isFirst: index == 0,
                        selection: projects, isSelected: projects.isSelected(artifact.url)
                    )
                }
                .listRowSeparator(.hidden)
            } header: {
                SectionHeaderLine {
                    heading("What the Build Left", Self.buildLeftNote)
                } actions: {
                    SelectMenu(
                        list: group.artifacts.selectableRows,
                        place: Text(verbatim: group.name),
                        selection: projects
                    )
                }
            }

            Section {
                backupsCheckbox
                    .listRowSeparator(.hidden)
                    .tag(Row.backups)
                    .id(Row.backups)
                let failures = projects.backupMarkFailures(in: group)
                if !failures.isEmpty {
                    Text(verbatim: Self.whyMarksFailed(failures))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if group.artifacts.contains(where: { projects.excludedFromAbove.contains($0.url) }) {
                    Text("Time Machine already leaves out some of these, through a folder above them or a rule of its own, so that part isn’t Peel’s to change.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Backups")
            }
        }
        .accessibilityLabel(Text(verbatim: group.name))
        .scrollBarBelowSectionHeaders()
        .dimmed(whileRescanning: projects.scanRun)
        .edgeBar(.bottom) {
            RemovalBar(
                page: group.page,
                isScanning: projects.isScanning,
                scan: projects.scanRun
            )
        }
        .fadesInColumn(whenRowsChange: group.artifacts.map(\.url))
        .navigationTitle(group.name)
        .toolbar(removing: .title)
    }

    private func press(_ row: Row) -> Bool {
        switch row {
        case .artifact(let url): return projects.toggle(url, among: Set(group.artifacts.selectableRows.selectable))
        case .backups:
            guard projects.canMarkForBackups(group) else { return false }
            leavesOutOfBackups.wrappedValue.toggle()
            return true
        }
    }

    private var leavesOutOfBackups: Binding<Bool> {
        Binding(
            get: { projects.isExcludedFromBackups(group) },
            set: { isExcluded in Task { await projects.setExcludedFromBackups(isExcluded, in: group) } }
        )
    }

    /// A checkbox beside its words rather than a `Toggle` that is the row, as the list's other rows are.
    private var backupsCheckbox: some View {
        let others = projects.markedByOthers(in: group).map(\.lastPathComponent)
        let othersNote = others.isEmpty ? nil : String(localized: "Time Machine already leaves out \(others.formatted(.list(type: .and))), which something other than Peel marked.")
        return Self.backupsCheckbox(
            isOn: leavesOutOfBackups, canMark: projects.canMarkForBackups(group),
            isChanging: projects.isChangingBackups(of: group),
            othersNote: othersNote, keepsNoMarks: projects.isOnADiskThatKeepsNoMarks(group)
        )
    }

    /// Off only while a change runs. Where Peel may mark none of these, a click says why instead.
    static func backupsCheckbox(
        isOn: Binding<Bool>, canMark: Bool, isChanging: Bool = false, othersNote: String?, keepsNoMarks: Bool = false
    ) -> some View {
        let title = String(localized: "Leave these out of Time Machine")
        let explanation = String(localized: Self.backupsNote)
        let onThisDisk = keepsNoMarks ? String(localized: Self.noMarksOnThisDisk) : nil
        return HStack(alignment: .checkboxTitleLine, spacing: 5) {
            ExplainingCheckbox(
                isOn: isOn,
                label: title,
                hint: [explanation, onThisDisk, othersNote].compactMap(\.self).joinedAsSentences(),
                whyNot: canMark || isChanging
                    ? nil : ExplainingCheckbox.WhyNot(heading: title, detail: onThisDisk ?? explanation)
            )
            .centeredOnALine()
            .disabled(isChanging)
            VStack(alignment: .leading, spacing: 2) {
                // The note stays open to read while the checkbox can't be used.
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("Leave these out of Time Machine")
                        .checkboxTitleLine()
                        .checkboxTitle()
                        .contentShape(.rect)
                        .onTapGesture { if canMark { isOn.wrappedValue.toggle() } }
                        .disabled(isChanging)
                        // The checkbox's label and hint already read the title and the note.
                        .accessibilityHidden(true)
                    InfoNote(about: Text("Leave these out of Time Machine"), detail: Text(Self.backupsNote), isAlbum: false)
                }
                if let othersNote {
                    Text(verbatim: othersNote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private var header: some View {
        PageHeader(systemImage: "folder") {
            Text(verbatim: group.name)
                .pageTitle()
                .helpWhereCut(Text(verbatim: group.name))
        } details: {
            Text(group.project.abbreviatedPath)
                .font(.subheadline.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            if group.lastChange == .recently {
                NoteBadge(
                    title: Text("Changed in the last 7 days"), systemImage: "hand.raised",
                    name: String(localized: "Changed in the last 7 days"),
                    detail: Text("Something in this project changed in the last 7 days, so none of it is selected for you.")
                )
            }
        } trailing: {
            // The size of all the folders listed, selected or not. The bar at the bottom shows the selection's size.
            TotalLabel(total: group.total, caption: Text("in here"))
        }
        .contextMenu {
            ItemMenu(url: group.project)
        }
    }

    private func detail(for artifact: ProjectArtifact) -> LocalizedStringResource {
        guard let tool = artifact.tool else { return "Marked as a cache" }
        return "Made by \(tool)"
    }

    private func warning(for artifact: ProjectArtifact) -> String? {
        switch artifact.keptBecause {
        case .heldBack(let heldBack):
            String(localized: heldBack.explanation(mayNeedFullDiskAccess: home.fullDiskAccessMayBeMissing))
        case .installedPackages:
            artifact.name == ".terraform"
                ? String(localized: "Not selected: it holds your current workspace and the last backend configuration, which `terraform init` doesn’t bring back.")
                : String(localized: "Not selected: these are installed packages, not build output.")
        case .genericName:
            String(localized: "Not selected: \(artifact.name) is a common folder name, so Peel leaves the choice to you.")
        case .changedRecently:
            String(localized: "Not selected: something in this project changed in the last 7 days.")
        case .lastChangeNotKnown:
            String(localized: "Not selected: this project is too large for Peel to tell when it last changed.")
        case .lastChangeNotReadInTime:
            String(localized: "Not selected: Peel couldn’t read this project in time to tell when it last changed.")
        case nil:
            nil
        }
    }
}

private extension ProjectArtifact {
    var row: ProjectDetailView.Row { .artifact(url) }
}

extension ProjectDetailView {
    static func whyMarksFailed(_ failures: [TimeMachineExclusion.Refusal]) -> String {
        let owners = failures.compactMap { failure -> String? in
            guard case .ownedByAnotherAccount(let name) = failure else { return nil }
            return name ?? String(localized: "another account")
        }
        let refused = failures.count { $0 == .refused }
        var sentences: [String] = []
        if !owners.isEmpty {
            let accounts = Set(owners).sorted().formatted(.list(type: .and))
            sentences.append(String(inflecting: "^[\(owners.count) folder](inflect: true) belonging to \(accounts) wouldn’t take the mark."))
        }
        if refused > 0 {
            sentences.append(String(inflecting: "macOS refused the mark on ^[\(refused) folder](inflect: true) without saying why."))
        }
        return sentences.joinedAsSentences()
    }
}
