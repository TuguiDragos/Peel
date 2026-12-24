import PeelCore
import SwiftUI

struct OrphanDetailView: View {
    @Environment(OrphanLibrary.self) private var orphans
    @Environment(HelperModel.self) private var helper
    @Environment(HomeModel.self) private var home
    @Environment(SelectionCarrier.self) private var carrier
    let group: OrphanGroup

    var body: some View {
        let isOnlyToRead = Self.isOnlyToRead(group, canUseHelper: helper.canAct)
        return List {
            header
                .listRowSeparator(.hidden)
            RemovalsHeldBanner()

            if let uninstaller = group.makersUninstaller {
                MakersUninstallerNotice(app: group.title, uninstaller: uninstaller, isForWhatIsLeft: true)
            }

            if let scan = orphans.scan, !isOnlyToRead {
                UnreadableFoldersNotice(
                    folders: scan.unreadableLocations.map(\.url),
                    needsFullDiskAccess: scan.needsFullDiskAccess
                )
            }
            let locked = group.items.count { $0.isLocked(canUseHelper: helper.canAct) }
            if locked > 0 {
                HelperRequiredBanner(need: .moving(locked))
            }

            if isOnlyToRead {
                FoundOnThisMacSection(count: group.items.count, size: SizeTotal(group.items.map(\.size))) {
                    rows(isReadOnly: true)
                }
            } else {
                Section {
                    rows(isReadOnly: false)
                } header: {
                    SectionHeaderLine {
                        Text("Files")
                    } actions: {
                        SelectMenu(
                            list: group.selectableRows(canUseHelper: helper.canAct),
                            place: Text(verbatim: group.title),
                            selection: orphans
                        )
                    }
                }
            }
        }
        .scrollBarBelowSectionHeaders()
        .dimmed(whileRescanning: orphans.scanRun)
        .edgeBar(.bottom) {
            if !isOnlyToRead || carrier.movesSomething(from: group.page) {
                RemovalBar(page: group.page, isScanning: orphans.isScanning, scan: orphans.scanRun)
            }
        }
        .fadesInColumn(whenRowsChange: group.items.map(\.id))
        .navigationTitle(group.title)
        .toolbar(removing: .title)
    }

    static let temporaryCopyNote: LocalizedStringResource = "It was a temporary copy, such as one an installer opens."

    /// True when a click can select none of the group's files: the page is then a list to read.
    static func isOnlyToRead(_ group: OrphanGroup, canUseHelper: Bool) -> Bool {
        group.selectableRows(canUseHelper: canUseHelper).selectable.isEmpty
    }

    @ViewBuilder
    private func rows(isReadOnly: Bool) -> some View {
        RemovalColumnHeaders(hasNoteColumn: hasNoteColumn)
        ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
            RemovalRow(
                url: item.url,
                icon: .symbol(item.kind.symbolName),
                detail: item.modificationDate.map { "Modified \($0, format: .sinceNow)" },
                kind: item.kind.title,
                warning: warning(for: item),
                size: item.size ?? 0,
                isMeasured: item.size != nil,
                isLocked: item.isLocked(canUseHelper: helper.canAct),
                isLeftAlone: item.leftAlone != nil,
                isFirst: index == 0,
                hasNoteColumn: hasNoteColumn,
                isReadOnly: isReadOnly,
                selection: orphans, isSelected: orphans.isSelected(item.url)
            )
        }
        .listRowSeparator(.hidden)
    }

    private var hasNoteColumn: Bool {
        group.items.contains { $0.modificationDate != nil || warning(for: $0) != nil }
    }

    private func warning(for item: OrphanItem) -> String? {
        let lines = [
            item.heldBack.map {
                String(localized: $0.explanation(mayNeedFullDiskAccess: home.fullDiskAccessMayBeMissing))
            },
            item.holdsDamagedSettings
                ? String(localized: "This settings file is damaged, so no app can read it.")
                : nil,
            item.leadsTo.map(Leftover.linkNote(leadingTo:)),
        ].compactMap(\.self)
        return lines.isEmpty ? nil : lines.joined(separator: "\n\n")
    }

    /// What the page says of a group no app Peel saw left behind, or nil when its badge names what may still use it.
    static func nobodyClaims(_ group: OrphanGroup) -> LocalizedStringResource? {
        switch group.confidence.reasons.first {
        case .running, .namedLikeAnInstalledApp, .loadedByOtherApps: nil
        case .nothingClaimsIt:
            "No app installed on this Mac claims these files. A tool, or an app under another name, may still use them."
        default: "No app installed on this Mac claims these files."
        }
    }

    static func whyNothingMoves(in group: OrphanGroup, mayNeedFullDiskAccess: Bool = false) -> String? {
        guard group.isLeftAlone else { return nil }
        guard let reason = group.sharedReason else {
            return String(localized: "Nothing here can be moved. Each file’s note says why.")
        }
        return String(localized: reason.explanation(mayNeedFullDiskAccess: mayNeedFullDiskAccess))
    }

    private var header: some View {
        PageHeader(systemImage: "questionmark.folder") {
            Text(verbatim: group.title)
                .pageTitle()
                .textSelection(.enabled)
                .help(Text(verbatim: group.title))
        } details: {
            if let badge = group.confidence.badge {
                Badge(title: badge, systemImage: group.confidence.systemImage, tint: group.confidence.tint, wraps: true)
            }
            if let remembered = group.rememberedApp {
                Text(verbatim: group.identifier)
                    .font(.subheadline.monospaced())
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("Peel last saw it on \(remembered.lastSeen, format: .dateTime.day().month().year()).")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    WhereSeenNote(app: remembered)
                }
            } else if let app = group.installedFor {
                let name = URL(filePath: app).deletingPathExtension().lastPathComponent
                Text("macOS installed these for \(name), at \((app as NSString).abbreviatingWithTildeInPath), which is no longer there.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let nobody = Self.nobodyClaims(group) {
                Text(nobody)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let why = Self.whyNothingMoves(in: group, mayNeedFullDiskAccess: home.fullDiskAccessMayBeMissing)
            if let why {
                Text(verbatim: why)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            OrphanGroupActions(
                documents: why == nil ? [] : group.items.filter { $0.leftAlone == .holdsDocuments }.map(\.url)
            ) {
                orphans.groupToGive = group
            }
        } trailing: {
            let movable = group.movable(canUseHelper: helper.canAct)
            if !movable.isNothing {
                TotalLabel(total: movable, caption: Text("to remove"))
                    .accessibilityLabel(Text("\(movable.text) can be moved to the Trash"))
            }
        }
    }
}

private struct WhereSeenNote: View {
    let app: RememberedApp
    @State private var isOpen = false
    /// Read off the main thread once the note opens, since the place may be on a disk that stopped answering.
    @State private var isStillThere = false

    var body: some View {
        Button { isOpen = true } label: {
            Image(systemName: "info.circle")
                .font(.callout.weight(.semibold))
                .foregroundStyle(isOpen ? Color.accentColor : .secondary)
                .padding(4)
                .contentShape(.rect)
        }
        .buttonStyle(keptAtRest: .plain)
        .padding(-4)
        .accessibilityLabel(Text("Where Peel saw it"))
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .trailing, spacing: 0) {
                NoteCard(
                    heading: Text("Where Peel saw it"),
                    detail: app.wasLastSeenInATemporaryCopy() ? Text(OrphanDetailView.temporaryCopyNote) : nil,
                    footnote: Text(verbatim: (app.lastPath as NSString).abbreviatingWithTildeInPath)
                )
                ActionRow {
                    if isStillThere {
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: app.lastPath)])
                        }
                    }
                    CopyButton(text: app.lastPath, title: "Copy Path")
                }
                .padding([.horizontal, .bottom], 14)
            }
            .frame(width: NoteCard.width)
            .environment(\.isAtRest, false)
            .task(id: app.lastPath) {
                isStillThere = await URL.present(among: [URL(filePath: app.lastPath)])?.isEmpty == false
            }
        }
    }
}

/// What a group's page offers under its words: Show in Finder for the documents it leaves alone, and This Belongs To….
struct OrphanGroupActions: View {
    let documents: [URL]
    let give: () -> Void

    var body: some View {
        FlowLayout {
            if !documents.isEmpty {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(documents)
                }
            }
            Button("This Belongs To…", action: give)
        }
    }
}
