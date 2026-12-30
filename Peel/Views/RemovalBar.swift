import PeelCore
import SwiftUI

struct RemovalBar: View {
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(ExclusionsStore.self) private var exclusions
    @Environment(SelectionCarrier.self) private var carrier
    @Environment(\.pageStanding) private var standing
    /// What the last removal moved while this bar was on screen, shown briefly in place of the selection.
    @State private var moved: RemovalBatch?
    /// What the question asks about: the parts as they were when Move to Trash was pressed.
    @State private var question: [CarriedSelection.Part] = []
    @State private var isAsking = false
    /// The open apps that keep part of the selection from moving, and those parts.
    @State private var kept: (apps: [String], parts: [CarriedSelection.Part]) = ([], [])
    @State private var rest: [CarriedSelection.Part] = []
    @State private var isAskingToQuit = false
    @State private var isShowingPages = false
    /// A selection History couldn't keep in one removal, which is refused before Peel asks to move it.
    @State private var tooMany: TooMany?
    /// The page's own words under the question, worked out when Move to Trash was pressed.
    @State private var pageMessage: Text?
    /// The apps last named in `waitingToQuit`, still named while the spinner stays up after the wait.
    @State private var waitingNames = ""
    private let purpose: Purpose
    /// True while the page scans. The bar then moves nothing, whatever is selected.
    let isScanning: Bool
    /// True while the page does other work that keeps the bar from moving anything, such as a removal of its own.
    /// The spinner then shows without the scan's count, which would be the count the last scan ended with.
    let isWorking: Bool
    /// What that work is, said beside the spinner on a page that says it nowhere else.
    var work: LocalizedStringResource?
    /// The page's scan. Its count of items read is shown beside the spinner.
    var scan: ScanRun?
    /// What the page waits for before the bar can move anything, where that is no scan. The spinner shows with it.
    var wait: LongWait?
    /// The button's title. iCloud Drive passes its own, since freeing a local copy isn't moving it to the Trash.
    var title: LocalizedStringResource = "Move to Trash"
    var systemImage = "trash"
    /// A short message about what the page's own action just did, shown in place of the selection, for an
    /// action History doesn't record (freeing iCloud files, for example).
    var notice: BarNotice?
    /// The page's own removal, counted beside the spinner while it moves.
    var progress: MoveProgress?
    /// The apps the page's removal waits for to quit.
    var waitingToQuit: String?
    /// iCloud Drive's Remove Downloads: the spinner says how far it got, and the button stops it.
    var removal: (progress: MoveProgress, stop: () -> Void)?
    /// False for an action History doesn't record, such as freeing iCloud downloads: it then waits only for the
    /// exclusions, and the bar never shows what History just moved.
    var recordsInHistory = true

    private enum Purpose {
        /// What the page itself selected, which `onRemove` acts on.
        case own(SizeTotal, hasSelection: Bool, isEnabled: Bool, onRemove: () -> Void)
        /// A storage tool's page: the bar counts and moves what is selected there and on every such page seen
        /// before (`SelectionCarrier`). `message` goes under the question when only this page's selection moves,
        /// and is asked for only then, since it can walk all the page holds.
        case carried(CarriedSelection.Page, message: (() -> Text)?)
    }

    private struct Reading {
        let total: SizeTotal
        let hasSelection: Bool
        /// How many pages the selection is on, when one of them is not this page.
        let pages: Int?
        let isEnabled: Bool
        let remove: () -> Void
    }

    /// A bar for what the page itself selected. `isSelectionMeasured` is false when a selected item's size is
    /// unknown, so the total shown is only a lower bound ("Over X").
    init(
        selectedSize: Int64,
        isSelectionMeasured: Bool = true,
        hasSelection: Bool,
        isScanning: Bool,
        isWorking: Bool = false,
        work: LocalizedStringResource? = nil,
        scan: ScanRun? = nil,
        isEnabled: Bool,
        onRemove: @escaping () -> Void,
        title: LocalizedStringResource = "Move to Trash",
        systemImage: String = "trash",
        notice: BarNotice? = nil,
        progress: MoveProgress? = nil,
        waitingToQuit: String? = nil,
        removal: (progress: MoveProgress, stop: () -> Void)? = nil,
        recordsInHistory: Bool = true
    ) {
        purpose = .own(
            SizeTotal(known: selectedSize, isComplete: isSelectionMeasured),
            hasSelection: hasSelection,
            isEnabled: isEnabled,
            onRemove: onRemove
        )
        self.isScanning = isScanning
        self.isWorking = isWorking
        self.work = work
        self.scan = scan
        self.title = title
        self.systemImage = systemImage
        self.notice = notice
        self.progress = progress
        self.waitingToQuit = waitingToQuit
        self.removal = removal
        self.recordsInHistory = recordsInHistory
    }

    /// A bar for a page of the storage tools, whose selection travels to the others' pages.
    init(
        page: CarriedSelection.Page,
        isScanning: Bool,
        isWorking: Bool = false,
        scan: ScanRun? = nil,
        waitingFor wait: LongWait? = nil,
        message: (() -> Text)? = nil
    ) {
        purpose = .carried(page, message: message)
        self.isScanning = isScanning
        self.isWorking = isWorking
        self.scan = scan
        self.wait = wait
    }

    private var page: CarriedSelection.Page? {
        if case .carried(let page, _) = purpose { page } else { nil }
    }

    /// The removal this bar counts: the carried selection's on a storage tool's page, the page's own otherwise.
    private var moving: MoveProgress? {
        page == nil ? progress : carrier.progress
    }

    private var reading: Reading {
        switch purpose {
        case .own(let total, let hasSelection, let isEnabled, let onRemove):
            return Reading(
                total: total,
                hasSelection: hasSelection,
                pages: nil,
                isEnabled: isEnabled && !isScanning && !isWorking,
                remove: onRemove
            )
        case .carried(let page, _):
            let parts = carrier.parts(from: page)
            return Reading(
                total: parts.total,
                hasSelection: !parts.isEmpty,
                pages: parts.contains { $0.page != page } ? parts.count : nil,
                isEnabled: !parts.isEmpty && !carrier.progress.isMoving && !isScanning && !isWorking && wait == nil,
                remove: { ask(about: parts) }
            )
        }
    }

    enum Words: Equatable {
        case nothingSelected
        case selected(SizeTotal)
    }

    /// What the bar says beside its button when nothing else is under way: a selection's size, even of an empty file,
    /// and Nothing selected only when nothing is.
    static func words(for total: SizeTotal, hasSelection: Bool) -> Words {
        hasSelection ? .selected(total) : .nothingSelected
    }

    static func mayAct(recordsInHistory: Bool, history: RemovalHistoryStore, exclusionsAreKnown: Bool) -> Bool {
        recordsInHistory ? history.mayMove : exclusionsAreKnown
    }

    var body: some View {
        let reading = reading
        let words = Self.words(for: reading.total, hasSelection: reading.hasSelection)
        let isEnabled = reading.isEnabled && Self.mayAct(
            recordsInHistory: recordsInHistory, history: history, exclusionsAreKnown: exclusions.exclusions.isKnown
        )
        let isShowingScan = isScanning && scan?.saysItRuns == true
        let saysItWaits = isShowingScan || wait?.isSaid == true
        // Read here, so the bar is drawn again when they change: its words read them only once the spinner shows.
        let names = waitingToQuit ?? waitingNames
        BusyShown(isBusy: moving?.isMoving == true) { isShowingMove in
            BusyShown(isBusy: waitingToQuit != nil) { isShowingWait in
                BusyShown(isBusy: isWorking) { isShowingWork in
                    FloatingBar(actionHelp: Text(title)) {
                        if let notice {
                            FigureAndWords {
                                Text(verbatim: notice.figure)
                                    .font(.barFigure)
                                    .monospacedDigit()
                            } words: {
                                Text(notice.words)
                                    .foregroundStyle(.secondary)
                            }
                        } else if let moved {
                            FigureAndWords {
                                Text(moved.size.known > 0
                                    ? moved.size.text
                                    : String(inflecting: "^[\(moved.records.count) item](inflect: true)"))
                                    .font(.barFigure)
                                    .monospacedDigit()
                            } words: {
                                Text("Moved", comment: "A label after a figure at the foot of a page, for a moment after a removal: a size, such as 303 kB, or a count, such as 3 items. Write it so it reads right after any figure, never as a form that agrees with the number or adds (s).")
                                    .foregroundStyle(.secondary)
                            }
                        } else if saysItWaits || isShowingWork {
                            ProgressView()
                                .controlSize(.small)
                            if isShowingScan {
                                ReadSoFar(scan: scan)
                                    .foregroundStyle(.secondary)
                            } else if let removal, removal.progress.isMoving {
                                Text("Removed \(removal.progress.moved, format: .number) of \(removal.progress.toMove, format: .number)")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            } else if let work {
                                Text(work)
                                    .foregroundStyle(.secondary)
                            }
                        } else if isShowingMove, let moving {
                            ProgressView()
                                .controlSize(.small)
                            MoveWords(moving: moving, quitGuard: .shared)
                        } else if isShowingWait {
                            ProgressView()
                                .controlSize(.small)
                            Text("Waiting for \(names) to quit")
                                .foregroundStyle(.secondary)
                        } else if let pages = reading.pages, let page {
                            // The pages go under the figure, so the capsule stays as wide as with the selection of one
                            // page, which fits beside the button in every language at the narrowest column.
                            Button {
                                isShowingPages = true
                            } label: {
                                VStack(alignment: .leading, spacing: 0) {
                                    figure(reading.total)
                                    SelectedOnPages(pages: pages)
                                        .foregroundStyle(.secondary)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .popover(isPresented: $isShowingPages, arrowEdge: .top) {
                                CarriedPartsList(page: page)
                            }
                        } else if words == .nothingSelected {
                            Text("Nothing selected")
                                .foregroundStyle(.secondary)
                        } else {
                            FigureAndWords {
                                figure(reading.total)
                            } words: {
                                Text("Selected", comment: "A label after a figure at the foot of a page: a size, such as 303 kB, or a count, such as 3 items. Write it so it reads right after any figure, as \"en la selección\" does, never as a form that agrees with the number or adds (s).")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } action: {
                        if isShowingWork, let removal, removal.progress.isMoving {
                            Button("Stop", systemImage: "xmark", action: removal.stop)
                                .help(Text("Stop removing downloads"))
                        } else if isShowingMove, let moving, moving.isLooking {
                            Button("Stop", systemImage: "xmark", action: moving.stopLooking)
                                .help(Text("Stop looking through this folder, which then stays where it is"))
                        } else if isShowingMove, let moving, moving.isReading {
                            Button("Stop", systemImage: "xmark", action: moving.stopReading)
                                .help(Text("Stop reading these copies, which then stay where they are"))
                        } else {
                            Button(String(localized: title), systemImage: systemImage, action: reading.remove)
                                .disabled(!isEnabled)
                        }
                    }
                    .showsAtOnce([saysItWaits, wait == nil])
                    .showsAtOnce(scan?.askedAnswers)
                    .motion(.step, .movement, value: isShowingMove)
                    .motion(.step, .movement, value: isShowingWait)
                    .motion(.step, .movement, value: isShowingWork)
                }
            }
        }
        .focusedSceneValue(
            \.moveToTrash,
            MenuCommand(title: title, isEnabled: isEnabled, perform: reading.remove).from(standing)
        )
        .motion(.step, .movement, value: reading.total)
        .motion(.step, .movement, value: reading.pages)
        .motion(.step, .movement, value: moved)
        .motion(.step, .movement, value: notice)
        .onChange(of: waitingToQuit, initial: true) { _, names in
            if let names { waitingNames = names }
        }
        .onChange(of: history.justMoved) { _, batch in
            if recordsInHistory { moved = batch }
        }
        .task(id: moved) {
            guard moved != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            moved = nil
        }
        .task(id: page) {
            if let page { carrier.saw(page) }
        }
        .confirmationDialog(Text.movingToTrash(question.itemCount, question.total), isPresented: $isAsking) {
            Button("Move to Trash") {
                let parts = question
                Task { await carrier.move(parts) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            questionMessage
        }
        .alert(
            Text("Peel can’t move ^[\(tooMany?.count ?? 0) item](inflect: true) at once"),
            isPresented: Binding(get: { tooMany != nil }, set: { if !$0 { tooMany = nil } }),
            presenting: tooMany
        ) { _ in
            Button("OK") {}
        } message: { tooMany in
            Text("History can keep at most ^[\(tooMany.most) item](inflect: true) in one removal, so it can put them back. Select fewer, and move the rest afterward.")
        }
        .alert(quitTitle, isPresented: $isAskingToQuit) {
            Button("Deselect Them") {
                for part in kept.parts { carrier.deselect(part) }
            }
            if !rest.isEmpty {
                // The question opens once the alert has closed: one window shows one of them at a time.
                Button("Move the Rest") { Task { askToMove(rest) } }
            }
            Button("OK") {}
                .keyboardShortcut(.defaultAction)
        }
    }

    private func figure(_ total: SizeTotal) -> some View {
        Text(total.text)
            .font(.barFigure)
            .monospacedDigit()
            .numberTransition(value: Double(total.known))
            .id(total.textKind)
    }

    private var quitTitle: Text {
        guard kept.apps.count > 1 else { return Text("Quit \(kept.apps.first ?? "") before removing its files.") }
        return Text("Quit \(RemovalFailureAlert.listed(kept.apps)) before removing their files.")
    }

    /// Asks before moving anything, unless open apps keep some of the parts: then they wait until the apps quit or
    /// their parts are deselected, and the alert offers to move the rest meanwhile.
    private func ask(about parts: [CarriedSelection.Part]) {
        if let tooMany = Self.tooMany(in: parts) {
            self.tooMany = tooMany
            return
        }
        let keptNow = carrier.kept(among: parts)
        if !keptNow.isEmpty {
            var named: Set<String> = []
            kept = (keptNow.map(\.app).filter { named.insert($0).inserted }, keptNow.map(\.part))
            rest = carrier.free(among: parts)
            isAskingToQuit = true
        } else {
            askToMove(parts)
        }
    }

    private func askToMove(_ parts: [CarriedSelection.Part]) {
        question = parts
        if case .carried(_, let message) = purpose {
            pageMessage = message?()
        }
        isAsking = true
    }

    /// Under the question: the page's own words when only its selection moves, and otherwise a line for each of the
    /// first pages, as many as an alert lists, and how many items the others hold. "Selected on N pages" lists all.
    @ViewBuilder
    private var questionMessage: some View {
        if case .carried(let page, _) = purpose, question.map(\.page) == [page] {
            pageMessage
        } else {
            Text(verbatim: Self.lines(for: question).joined(separator: "\n"))
        }
    }

    /// How many items `parts` hold and how many History can keep in one removal, when they hold more.
    static func tooMany(in parts: [CarriedSelection.Part]) -> TooMany? {
        let urls = parts.flatMap(\.sizes.keys)
        let most = RemovalLog.mostAtOnce(of: urls)
        return most < urls.count ? TooMany(count: urls.count, most: most) : nil
    }

    struct TooMany: Equatable {
        let count: Int
        let most: Int
    }

    static func lines(for parts: [CarriedSelection.Part]) -> [String] {
        let listed = parts.prefix(RemovalFailureAlert.mostListed)
        var lines = listed.map(line)
        let rest = parts.dropFirst(listed.count).reduce(0) { $0 + $1.count }
        if rest > 0 {
            lines.append(String(inflecting: "And ^[\(rest) more item](inflect: true)."))
        }
        return lines
    }

    private static func line(_ part: CarriedSelection.Part) -> String {
        switch part.total.reading {
        case .exactly(0):
            String(inflecting: "\(part.title): ^[\(part.count) item](inflect: true)")
        case .exactly(let size):
            String(inflecting: "\(part.title): ^[\(part.count) item](inflect: true), \(size.byteCount)")
        case .atLeast(let size):
            String(inflecting: "\(part.title): ^[\(part.count) item](inflect: true), over \(size.byteCount)")
        case .unknown:
            String(inflecting: "\(part.title): ^[\(part.count) item](inflect: true), size unknown")
        }
    }
}

struct MoveWords: View {
    let moving: MoveProgress
    let quitGuard: QuitGuard

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if moving.isLooking {
                    Text("Looked at ^[\(moving.lookedAt) item](inflect: true)")
                } else if moving.isReading, moving.bytesToRead > 0 {
                    Text("\(min(moving.bytesRead, moving.bytesToRead).byteCount) of \(moving.bytesToRead.byteCount)")
                } else if !moving.isReading {
                    Text("Moved \(moving.moved, format: .number) of \(moving.toMove, format: .number)")
                }
            }
            .monospacedDigit()
            Group {
                if quitGuard.isQuitWaiting {
                    Text("Peel quits after this")
                } else if moving.isReading {
                    Text("Reading contents…")
                }
            }
            .font(moving.isReading && moving.bytesToRead == 0 ? nil : .subheadline)
        }
        .foregroundStyle(.secondary)
    }
}

struct SelectedOnPages: View {
    let pages: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("Selected on ^[\(pages) page](inflect: true)", comment: "Under the figure in the bar at the foot of a page, when the selection is on several pages: the figure is a size, such as 426 kB. Word Selected as the bar's own \"Selected\" is worded, agreeing with no number but the pages'.")
            Image(systemName: "chevron.up")
                .font(.caption2.weight(.semibold))
                .besideWords(in: .subheadline)
                .accessibilityHidden(true)
        }
        .font(.subheadline)
    }
}

extension Font {
    /// The figure in a floating bar. It has a fixed size rather than a text style, since the bar is one line tall.
    static let barFigure = Font.system(size: 14, weight: .bold)
}

struct BarNotice: Equatable {
    let id = UUID()
    let figure: String
    let words: LocalizedStringResource
}
