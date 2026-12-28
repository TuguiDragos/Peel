import AppKit
import PeelCore
import SwiftUI

struct HistoryDetailView: View {
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(HelperModel.self) private var helper
    @Environment(\.pageStanding) private var pageStanding
    /// Nil until the disk has answered. An empty value would show every record as gone from the Trash for a
    /// moment, and offer to forget records that are still there.
    @State private var standing: RemovalStanding?
    @State private var isAskingToForget = false
    /// What a Put Back waits for the person's word on: items going back into places macOS guards from records Peel
    /// can't check.
    @State private var guardedPutBack: (records: [RemovalRecord], places: [GuardedPlace], items: Int)?
    @State private var isAskingToForgetAway = false
    let batch: RemovalBatch

    /// What the question before a Put Back into places macOS guards says, of the one item or the several whose
    /// records Peel can't check.
    static func guardedQuestion(items: Int, places: [String]) -> String {
        let places = places.formatted(.list(type: .and))
        return items == 1
            ? String(localized: "Peel cannot tell whether one item was in \(places) before it moved to the Trash, and another program may be sending it there. Put it back only if it was there.")
            : String(inflecting: "Peel cannot tell whether ^[\(items) item](inflect: true) were in \(places) before they moved to the Trash, and another program may be sending them there. Put them back only if they were there.")
    }

    /// What putting back what is on a disk that is not connected needs, said of one item or of several.
    static func connectTheDisk(for count: Int) -> String {
        count == 1
            ? String(localized: "Connect the disk to put it back from its Trash.")
            : String(localized: "Connect the disk to put them back from its Trash.")
    }

    static func forgettingAway(_ count: Int) -> String {
        count == 1
            ? String(localized: "History stops listing it. If the disk comes back, what is in its Trash can only be dragged out in Finder.")
            : String(localized: "History stops listing them. If the disk comes back, what is in its Trash can only be dragged out in Finder.")
    }

    /// The id of the page's task: the batch, and each time History was read again. When either changes, the page
    /// reads the disk again, since the Trash may have been emptied in the meantime.
    private struct Look: Hashable {
        let batch: RemovalBatch
        let trashLooks: Int
    }

    var body: some View {
        // A quick Put Back shows nothing, as a quick removal doesn't; the button stays off all the same.
        BusyShown(isBusy: history.isRestoring) { isShowingRestore in
            page(isShowingRestore: isShowingRestore)
        }
        // While the keyboard focus is in this page, its bar included, Edit > Select and Command-A act on its items;
        // elsewhere, on the removals, as the list beside it offers them to the whole window.
        .focusedValue(\.selectRows, standing.flatMap(itemCommands(in:))?.from(pageStanding))
    }

    private func page(isShowingRestore: Bool) -> some View {
        CheckboxList(rows: standing == nil ? [] : batch.records.map(\.id), press: press) {
            Self.header(of: batch, restorable: standing?.restorableSize)
                .listRowSeparator(.hidden)
            RemovalsHeldBanner(isOnHistoryPage: true)

            // The records appear only once the disk has answered, so no row changes after it is drawn.
            if let standing {
                records(in: standing, isShowingRestore: isShowingRestore)
            }
        }
        .accessibilityLabel(Text(verbatim: batch.title))
        .scrollBarBelowSectionHeaders()
        .edgeBar(.bottom) {
            let selectedCount = standing?.selectedCount(in: history.selectedIDs) ?? 0
            RestoreBar(
                count: selectedCount,
                isRestoring: isShowingRestore,
                isEnabled: selectedCount > 0 && !history.isRestoring && history.mayMove
            ) {
                guard let standing else { return }
                let selected = standing.selected(among: batch.records, in: history.selectedIDs)
                Task {
                    let guarded = await history.guardedPlaces(among: selected)
                    guard guarded.places.isEmpty else {
                        guardedPutBack = (selected, guarded.places, guarded.items)
                        return
                    }
                    await history.restore(selected, canUseHelper: helper.canAct)
                }
            }
        }
        .alert(
            Text("Put back into a place macOS guards?"),
            isPresented: Binding(get: { guardedPutBack != nil }, set: { if !$0 { guardedPutBack = nil } }),
            presenting: guardedPutBack
        ) { asked in
            Button("Put Back") {
                Task {
                    await history.restore(
                        asked.records, canUseHelper: helper.canAct, confirmed: Set(asked.places)
                    )
                }
            }
            Button("Cancel", role: .cancel) {}
                .keyboardShortcut(.defaultAction)
        } message: { asked in
            Text(verbatim: Self.guardedQuestion(items: asked.items, places: asked.places.map(\.name)))
        }
        .toolbar(removing: .title)
        .task(id: Look(batch: batch, trashLooks: history.trashLooks)) {
            let standing = await RemovalStanding.of(batch.records)
            // A look that a newer one replaced leaves its answer.
            guard !Task.isCancelled else { return }
            self.standing = standing
        }
    }

    private func press(_ row: RemovalRecord.ID) -> Bool {
        guard !history.isRestoring, standing?.restorable.contains(row) == true,
              let record = batch.records.first(where: { $0.id == row }) else { return false }
        history.setSelected(!history.isSelected(record), record)
        return true
    }

    @ViewBuilder
    private func records(in standing: RemovalStanding, isShowingRestore: Bool) -> some View {
        if standing.missingCount > 0 {
            Notice(
                title: Text("^[\(standing.missingCount) item](inflect: true) left the Trash"),
                detail: Text("Peel can only put back what is still there.")
            ) {
                Button("Forget") {
                    isAskingToForget = true
                }
                .tint(.red)
                .disabled(!history.mayMove)
            }
            .listRowSeparator(.hidden)
            .confirmationDialog(Text(verbatim: String(inflecting: "Forget ^[\(standing.missingCount) item](inflect: true)?")), isPresented: $isAskingToForget) {
                Button("Forget", role: .destructive) {
                    // Looked at again first: an item can come back to the Trash, or stop being visible, meanwhile.
                    let missing = standing.missing(among: batch.records)
                    Task { await history.forget(await RemovalStanding.stillGone(missing)) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("History stops listing what has already left the Trash, so nothing on your Mac changes.")
            }
        }

        // Whether these are still in the Trash is not known, so the page never offers to forget them.
        if !standing.notKnown.isEmpty {
            Notice(
                title: Text("Peel can’t look in the Trash right now"),
                detail: Text(verbatim: [
                    String(localized: "History keeps what it can’t see until Peel can look again."),
                    String(localized: "macOS answered: \(standing.whyNotKnown.map(\.localizedDescription).joinedAsSentences())"),
                ].joinedAsSentences()),
                kind: .note
            ) {}
            .listRowSeparator(.hidden)
        }

        // They may still be in the Trash of their disk, so forgetting them asks its own question, for a disk that
        // won't come back.
        if !standing.away.isEmpty {
            Notice(
                title: Text("^[\(standing.away.count) item](inflect: true) on a disk that isn’t connected"),
                detail: Text(verbatim: Self.connectTheDisk(for: standing.away.count)),
                kind: .note
            ) {
                Button("Forget") {
                    isAskingToForgetAway = true
                }
                .tint(.red)
                .disabled(!history.mayMove)
            }
            .listRowSeparator(.hidden)
            .confirmationDialog(
                Text(verbatim: String(inflecting: "Forget ^[\(standing.away.count) item](inflect: true) on a disk that is not connected?")),
                isPresented: $isAskingToForgetAway
            ) {
                Button("Forget", role: .destructive) {
                    let away = batch.records.filter { standing.away.contains($0.id) }
                    Task { await history.forget(await RemovalStanding.stillAway(away)) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(verbatim: Self.forgettingAway(standing.away.count))
            }
        }

        Section {
            ForEach(batch.records) { record in
                HistoryRecordRow(
                    history: history,
                    record: standing.located(record),
                    place: place(of: record, in: standing),
                    failure: history.failures[record.id],
                    isSelected: history.isSelected(record),
                    isFirst: record.id == batch.records.first?.id
                )
            }
            .listRowSeparator(.hidden)
        } header: {
            SectionHeaderLine {
                Text("Items")
            } actions: {
                if let commands = itemCommands(in: standing) {
                    let isAllSelected = !commands.all.isEnabled
                    Button {
                        (isAllSelected ? commands.none : commands.all).perform()
                    } label: {
                        Text(isAllSelected ? "Deselect All" : "Select All")
                            .minimumTarget()
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .disabled(isShowingRestore)
    }

    /// Select All and Deselect All over the items that can still be put back, for the heading and, while this page
    /// has the keyboard focus, for Edit > Select and Command-A.
    private func itemCommands(in standing: RemovalStanding) -> SelectCommands? {
        guard !standing.restorable.isEmpty else { return nil }
        let list = SelectableRows(
            rows: batch.records.map(\.id), selectable: standing.restorable, recommended: standing.restorable
        )
        let selected = history.selectedIDs
        return SelectCommands(
            part: nil,
            all: MenuCommand(title: "Select All", isEnabled: !list.isAllSelected(in: selected)) { [history] in
                history.selectedIDs = list.selectingAll(in: history.selectedIDs)
            },
            none: MenuCommand(title: "Deselect All", isEnabled: list.rows.contains(where: selected.contains)) { [history] in
                history.selectedIDs = list.deselectingAll(in: history.selectedIDs)
            }
        )
    }

    /// The head of a removal's page: its title with the count of items beside it, when it moved, and the size of what
    /// can still be put back. Until the disk has answered, `restorable` is nil and the size is the batch's own total.
    static func header(of batch: RemovalBatch, restorable: SizeTotal?) -> some View {
        PageHeader(systemImage: batch.tool?.systemImage ?? "clock.arrow.circlepath") {
            TitleWithCount(count: batch.records.count, systemImage: "doc.on.doc") {
                Text(verbatim: batch.title)
                    .pageTitle()
                    .textSelection(.enabled)
                    .helpWhereCut(Text(verbatim: batch.title))
            }
        } details: {
            TimelineView(.everyMinute) { context in
                if SinceNow.isLater(batch.date, than: context.date) {
                    Text("Moved to the Trash on \(batch.date, format: .dateTime.day().month(.wide).year().hour().minute()).")
                } else {
                    Text("Moved to the Trash \(batch.date, format: .sinceNow), on \(batch.date, format: .dateTime.day().month(.wide).year().hour().minute()).")
                }
            }
                .font(.callout)
                .foregroundStyle(.secondary)
            if !batch.tools.isEmpty {
                FlowLayout {
                    ForEach(batch.tools, id: \.self) { tool in
                        Badge(title: Text(tool.title), systemImage: tool.systemImage)
                    }
                }
                .padding(.top, 2)
            }
        } trailing: {
            // VoiceOver reads the figure and its caption as one element, since `TotalLabel` combines them.
            TotalLabel(
                total: restorable ?? batch.size,
                caption: restorable == nil ? Text("moved") : Text("to put back")
            )
        }
    }

    private func place(of record: RemovalRecord, in standing: RemovalStanding) -> RecordPlace {
        if standing.inTrash.contains(record.id) { return .inTrash }
        if standing.away.contains(record.id) { return .onADiskThatIsAway }
        if standing.notKnown.contains(record.id) { return .notKnown }
        return .gone
    }

}

private struct RestoreBar: View {
    let count: Int
    let isRestoring: Bool
    let isEnabled: Bool
    let onRestore: () -> Void

    var body: some View {
        FloatingBar(actionHelp: Text("Put Back")) {
            if isRestoring {
                ProgressView()
                    .controlSize(.small)
                Text("Putting back…")
                    .foregroundStyle(.secondary)
            } else {
                FigureAndWords {
                    Text("^[\(count) item](inflect: true)")
                        .font(.barFigure)
                        .monospacedDigit()
                        .numberTransition(value: Double(count))
                } words: {
                    Text("Selected", comment: "A label after a figure at the foot of a page: a size, such as 303 kB, or a count, such as 3 items. Write it so it reads right after any figure, as \"en la selección\" does, never as a form that agrees with the number or adds (s).")
                        .foregroundStyle(.secondary)
                }
            }
        } action: {
            // No Command-Z shortcut: the Edit menu's Undo already uses that key, and someone undoing a typo in
            // the list's search field is not asking to put the selected files back.
            Button("Put Back", systemImage: "arrow.uturn.backward", action: onRestore)
                .disabled(!isEnabled)
        }
        .motion(value: count)
        .motion(value: isRestoring)
    }
}

/// Where a removed item is, as read from the disk.
enum RecordPlace {
    case inTrash
    case onADiskThatIsAway
    case notKnown
    case gone

    /// What stands in place of the checkbox of a record that can't be put back: the crossed-out Trash History marks
    /// what left the Trash with, a disk that isn't there, or a question.
    var symbolName: String? {
        switch self {
        case .inTrash: nil
        case .gone: "trash.slash.fill"
        case .onADiskThatIsAway: "externaldrive.badge.xmark"
        case .notKnown: "questionmark.circle"
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .gone: "No longer in the Trash"
        case .inTrash: "In the Trash"
        case .onADiskThatIsAway: "On a disk that isn’t connected"
        case .notKnown: "Peel can’t look in the Trash right now"
        }
    }
}

private enum RecordNote {
    case sharedStorage
    case loadsAfterARestart
    case replacementStandsInItsPlace

    var text: LocalizedStringResource {
        switch self {
        case .sharedStorage: "It shared most of its storage with another copy, so moving it freed only its own part."
        case .loadsAfterARestart: "Once put back, macOS loads this audio driver only after you restart your Mac."
        case .replacementStandsInItsPlace:
            "Another version of it is in its place now, so Put Back moves that one to the Trash first, where History keeps it."
        }
    }
}

/// One record's row. It is a view of its own and takes the store rather than a `Binding`, so a change redraws
/// only the row it affects, not the whole batch (see `RowSelection`).
struct HistoryRecordRow: View {
    let history: RemovalHistoryStore
    /// The record with its places as they are now, which are not where they were when its disk is mounted elsewhere.
    let record: RemovalRecord
    let place: RecordPlace
    /// Why the last Put Back left this item in the Trash, said under it.
    let failure: RestoreFailure?
    let isSelected: Bool
    var isFirst = false

    var body: some View {
        MarkBeforeLines(spacing: 5) {
            ExplainingCheckbox(
                isOn: Binding(get: { isSelected }, set: { history.setSelected($0, record) }),
                label: [record.originalURL.abbreviatedPath, String(localized: place.title), record.size.byteCount]
                    .joined(separator: ", "),
                hint: hint,
                whyNot: whyNot
            )
        } lines: {
            item
                .contentShape(.rect)
                .onTapGesture {
                    if whyNot == nil { history.setSelected(!isSelected, record) }
                }
                .checkboxTitle()
                // The checkbox's label already reads the record.
                .accessibilityHidden(true)
        }
        .tableRow(isFirst: isFirst)
        .contextMenu {
            if place == .inTrash {
                Button("Show in Finder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([record.trashedURL])
                }
            }
            Button("Copy Path", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(record.originalURL.fullPath, forType: .string)
            }
        }
    }

    private var whyNot: ExplainingCheckbox.WhyNot? {
        Self.whyNot(at: place)
    }

    /// Why a record cannot be selected, with the symbol of its place in place of its checkbox: only what is still in
    /// the Trash can be put back.
    static func whyNot(at place: RecordPlace) -> ExplainingCheckbox.WhyNot? {
        guard let symbol = place.symbolName else { return nil }
        let detail = place == .gone ? String(localized: "It is no longer in the Trash, so there is nothing to put back.") : ""
        return ExplainingCheckbox.WhyNot(heading: String(localized: place.title), detail: detail, symbol: symbol)
    }

    /// VoiceOver hears the checkbox and not the lines under it, so its hint says them too.
    private var hint: String? {
        let lines = notes.map { String(localized: $0.text) } + [failure?.explanation].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joinedAsSentences()
    }

    private var notes: [RecordNote] {
        var notes: [RecordNote] = record.sharedStorage == true ? [.sharedStorage] : []
        if place == .inTrash, AudioDrivers.isOne(record.originalURL) { notes.append(.loadsAfterARestart) }
        if place == .inTrash, record.trashedItem.replacementStandsInItsPlace {
            notes.append(.replacementStandsInItsPlace)
        }
        return notes
    }

    private var item: some View {
        MarksAfterLines(spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.originalURL.abbreviatedPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .helpWhereCut(Text(verbatim: record.originalURL.fullPath))
                    ForEach(notes, id: \.self) { note in
                        Text(note.text)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let failure {
                        StatusLabel(title: Text(verbatim: failure.explanation))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 12)
            }
        } marks: {
            Text(record.size.byteCount)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}
