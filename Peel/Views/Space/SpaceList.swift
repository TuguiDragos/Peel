import PeelCore
import SwiftUI

struct SpaceList: View {
    static func deleteNote(_ command: String) -> LocalizedStringResource {
        "Peel does not remove snapshots, since a deleted one cannot be put back. `\(command)` deletes Time Machine snapshots, if you are sure."
    }

    /// What an area's row says in its circled i about why its size is unknown, or nil when the row shows only its
    /// figure. An area macOS keeps closed until Peel has Full Disk Access reads Unknown alone: the note above the list
    /// says why, and the area's page offers to turn it on.
    static func whyUnknown(of item: SpaceItem) -> Text? {
        switch item.whyUnknown {
        case .ranOutOfTime: Text("Peel stopped measuring after ^[\(Int(FileSize.budget)) second](inflect: true).")
        case .couldNotBeRead: Text("Peel could not read all of it.")
        case .needsFullDiskAccess, nil: nil
        }
    }

    @Environment(SpaceLibrary.self) private var space
    @Environment(HelperModel.self) private var helper
    @State private var isRescanning = false
    @State private var searchText = ""
    /// How tall the disk's strip at the top of the page is, for the page's skeleton.
    @State private var stripHeight = 0.0

    private func listed(in category: SpaceItem.Category, of report: SpaceReport) -> [SpaceItem] {
        let items = report.items(in: category)
        guard !searchText.isEmpty else { return items }
        return items.filter { SearchText.matches(String(localized: $0.words.title), searchText) }
    }

    private var shownAreas: [SpaceItem] {
        guard let report = space.report else { return [] }
        return SpaceItem.Category.allCases.flatMap { listed(in: $0, of: report) }
    }

    private var isFindingNothing: Bool {
        guard let report = space.report, !searchText.isEmpty else { return false }
        return SpaceItem.Category.allCases.allSatisfy { listed(in: $0, of: report).isEmpty }
    }

    var body: some View {
        @Bindable var space = space

        List(selection: $space.selection) {
            if let report = space.report {
                storage(report)
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { stripHeight = $0 }
                    .listRowSeparator(.hidden)
                if report.needsFullDiskAccess {
                    FullDiskAccessOffNotice()
                }
                // Both messages are rows under the storage strip, not an overlay on the list, so the disk's
                // figures stay visible when no item is listed.
                if report.items.isEmpty {
                    ContentUnavailableView(
                        "Nothing Big Found",
                        systemImage: "checkmark.seal",
                        description: Text("None of the places Peel checks here takes up enough room to report.")
                    )
                    .listRowSeparator(.hidden)
                } else if isFindingNothing {
                    ContentUnavailableView.search(text: searchText)
                        .listRowSeparator(.hidden)
                }
                ForEach(SpaceItem.Category.allCases, id: \.self) { category in
                    let items = listed(in: category, of: report)
                    if !items.isEmpty {
                        Section {
                            ForEach(items) { item in
                                SpaceRow(item: item)
                                    .tag(item.id)
                            }
                            .listRows()
                        } header: {
                            Text(category.title)
                        }
                    }
                }
                if !report.keptElsewhere.isEmpty {
                    Section {
                        ForEach(report.keptElsewhere, id: \.self) { place in
                            NotSearchedRow(place: place)
                        }
                        .listRows()
                    } header: {
                        Text(NotSearched.heading)
                    }
                }
            }
        }
        .accessibilityLabel(Text(Tool.space.title))
        .scrollBarBelowSectionHeaders(space.report?.items.isEmpty == false)
        .scanState(
            space.report != nil ? .content : space.scanRun.wasStopped ? .stopped : .scanning(.walk),
            isRescanning: isRescanning,
            scan: space.scanRun, rows: space.report.map { Self.rows(of: $0, strip: stripShape) }
        ) {
            EmptyView()
        } skeleton: {
            SpaceSkeleton()
        }
        .remembersSkeletonShape(of: .space) { space.report.map { SpaceSkeleton.shape(of: $0, strip: stripShape) } }
        .columnSearch(
            text: $searchText, prompt: "Search Space",
            when: space.report?.items.isEmpty == false || space.report == nil && !space.scanRun.wasStopped
                && SkeletonShapes.listed(2..<(2 + SpaceItem.Category.allCases.count), of: .space)
        )
        .navigationTitle(Text(Tool.space.title))
        .announcesScan(space.isScanning, found: space.summary, wasStopped: space.scanRun.wasStopped)
        .toolbar {
            ToolbarItem {
                let shown = shownAreas
                SelectOnEveryPage(
                    pages: SelectablePages(shown.compactMap { item in
                        space.plans[item.id].map { (item.page, $0.selectableRows(canUseHelper: helper.canAct)) }
                    }),
                    selection: space,
                    reading: shown.contains { !$0.isReadOnly && space.plans[$0.id] == nil }
                        ? { await space.planEvery(shown) } : nil,
                    isDisabled: space.isScanning
                ) { page in
                    guard space.selection == nil, let item = shown.first(where: { $0.page == page }) else { return }
                    space.selection = item.id
                }
            }
            ToolbarItem {
                RescanButton(isRunning: $isRescanning, isDisabled: space.isRemoving, scan: space.scanRun) {
                    await space.rescan()
                }
            }
        }
        .task {
            if #available(macOS 27, *) { Task { await space.readAppleIntelligence() } }
            if space.report != nil { await space.readDisks() }
            guard space.report == nil, !space.scanRun.isWaitedFor, !space.scanRun.wasStopped else { return }
            await space.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if #available(macOS 27, *) { Task { await space.readAppleIntelligence() } }
            Task { await space.readDisks() }
        }
        .task(id: space.scansShown) { await space.askAgainForWhatRanOutOfTime() }
        .rescanOnExclusionChange("SpaceList") { await space.refresh() }
        .rescanAfterPutBack(.space) { await space.refresh() }
    }

    /// The areas and the notes that stand over them, each by its kind and never by its figure, so the column fades when
    /// one comes or goes.
    static func rows(of report: SpaceReport, strip: [Int]) -> [AnyHashable] {
        [AnyHashable(strip.dropFirst().map(SpaceSkeleton.kind(of:))), AnyHashable(report.needsFullDiskAccess)]
            + report.items.map { AnyHashable($0.id) }
    }

    /// The disk's strip as its skeleton keeps it: how tall it was, then each note under it.
    private var stripShape: [Int] {
        var notes = [Int(stripHeight.rounded())]
        if let disk = space.disks.first {
            if let purgeable = disk.purgeable, purgeable > 0 {
                notes.append(SpaceSkeleton.purgeable)
            } else if disk.purgeable == nil {
                notes.append(SpaceSkeleton.purgeableUnknown)
            }
            let kept = space.report?.snapshots.first { $0.volume == disk.snapshotVolume }
            if let list = kept?.snapshots, !list.isEmpty {
                notes.append(SpaceSkeleton.snapshots)
            } else if let kept, kept.snapshots == nil {
                notes.append(SpaceSkeleton.snapshotsUnknown)
            }
        }
        if #available(macOS 27, *), space.appleIntelligenceIsOn, AppleIntelligence.onThisMac != nil {
            notes.append(SpaceSkeleton.appleIntelligence)
        }
        if space.hasModels {
            notes.append(SpaceSkeleton.models | SkeletonFigure.kept(space.models ?? SpaceSkeleton.modelsLastTime) << 3)
        }
        return notes
    }

    private func storage(_ report: SpaceReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            DiskBands(disks: space.disks, snapshots: report.snapshots)
            if #available(macOS 27, *), space.appleIntelligenceIsOn, let size = AppleIntelligence.onThisMac {
                RowLine.divider
                SpaceFact(
                    title: Text("Apple Intelligence"), figure: String(localized: "Up to \(size.byteCount)"),
                    note: Text("Apple Intelligence can keep up to \(size.byteCount) on this Mac, by Apple’s figure."),
                    link: Links.appleIntelligenceGuide,
                    linkTitle: String(localized: "How to Turn Off Apple Intelligence Features, in the Mac User Guide")
                )
            }
            if space.hasModels {
                RowLine.divider
                ModelsFact(
                    models: space.models, lastTime: SpaceSkeleton.modelsLastTime, note: space.models.map(modelsLine)
                )
            }
        }
        .padding(.vertical, 6)
    }

    private static let whyNotMeasured: [HoldBack] = [.notMeasured, .couldNotBeRead, .closedByPermissions]

    static func modelsSentence(_ reading: SizeTotal.Reading) -> LocalizedStringResource {
        switch reading {
        case .exactly(let size): "The AI models and datasets the Developer page lists take \(size.byteCount)."
        case .atLeast(let size): "The AI models and datasets the Developer page lists take over \(size.byteCount)."
        case .unknown: "Peel could not measure the AI models and datasets the Developer page lists."
        }
    }

    private func modelsLine(_ total: SizeTotal) -> Text {
        switch total.reading {
        case .exactly, .atLeast: Text(Self.modelsSentence(total.reading))
        case .unknown:
            Text(verbatim: ([String(localized: Self.modelsSentence(.unknown))]
                + Self.whyNotMeasured.filter(space.modelsNotMeasured.contains).map {
                    switch $0 {
                    case .couldNotBeRead: String(localized: "macOS kept Peel out of a folder of theirs.")
                    case .closedByPermissions: String(localized: "A folder of theirs has permissions of its own that keep your account out.")
                    default: String(localized: "Measuring a folder of theirs took too long.")
                    }
                }).joined(separator: " "))
        }
    }
}

/// The line on the AI models and datasets. When it comes before their size it keeps the room of what they took last
/// time, or of the widest a size gets, and the column fades in once for a size that needs more.
struct ModelsFact: View {
    private let models: SizeTotal?
    private let note: Text?
    @State private var room: SizeTotal?

    init(models: SizeTotal?, lastTime: @autoclosure () -> SizeTotal?, note: Text?) {
        self.models = models
        self.note = note
        _room = State(initialValue: models == nil ? lastTime() ?? SizeTotal([888_880_000_000]) : nil)
    }

    /// Whether `models` can make the line wrap as it comes: it is wider than the room kept for it or, where the line
    /// came with its size, it says "Over" or "Unknown".
    static func mayWrap(_ models: SizeTotal?, room: SizeTotal?) -> Bool {
        guard let models else { return false }
        return room.map { width(of: models) > width(of: $0) } ?? !models.isComplete
    }

    private static func width(of size: SizeTotal) -> Double {
        let points = NSFont.preferredFont(forTextStyle: .callout).pointSize
        let font = NSFont.monospacedDigitSystemFont(ofSize: points, weight: .regular)
        return (size.text as NSString).size(withAttributes: [.font: font]).width
    }

    var body: some View {
        SpaceFact(
            title: Text("AI models and datasets"), figure: models?.text, room: room?.text,
            note: note ?? Text("Checking…")
        ) {
            Button {
                Navigator.shared.requestedTool = .developer
            } label: {
                Text("Open Developer")
                    .minimumTarget()
            }
            .buttonStyle(.link)
        }
        .fadesInColumn(on: Self.mayWrap(models, room: room))
    }
}

/// A fact under the disk's strip, as a row: its title, its circled i, what it leads to, and its figure at the end, or
/// the room of `room` until the figure comes.
private struct SpaceFact<Leads: View>: View {
    let title: Text
    let figure: String?
    var room: String?
    let note: Text
    var link: URL?
    var linkTitle: String?
    @ViewBuilder var leads: Leads

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            title
                .foregroundStyle(.secondary)
                .wrapsInARow()
            InfoNote(about: title, detail: note, link: link, linkTitle: linkTitle, isAlbum: false)
            leads
            Spacer(minLength: 8)
            ZStack(alignment: .trailingFirstTextBaseline) {
                if let room {
                    Text(verbatim: room)
                        .hidden()
                }
                Text(verbatim: figure ?? "")
                    .animation(Motion.touch.animation) { $0.opacity(figure == nil ? 0 : 1) }
            }
            .monospacedDigit()
            .fixedSize()
        }
        .font(.callout)
    }
}

extension SpaceFact where Leads == EmptyView {
    init(title: Text, figure: String, note: Text, link: URL? = nil, linkTitle: String? = nil) {
        self.init(title: title, figure: figure, note: note, link: link, linkTitle: linkTitle) { EmptyView() }
    }
}

/// Each disk Space shows, with what macOS clears from it by itself and the snapshots kept on it. A disk is named only
/// when there are two: the startup disk, and the one the home folder is kept on.
struct DiskBands: View {
    let disks: [DiskSpace]
    let snapshots: [DiskSnapshots]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(disks, id: \.snapshotVolume) { disk in
                VStack(alignment: .leading, spacing: 8) {
                    if disks.count > 1, let name = disk.name {
                        Text(verbatim: name)
                            .font(.callout.weight(.semibold))
                    }
                    StorageStrip(storage: disk.storage)
                    if let purgeable = disk.purgeable, purgeable > 0 {
                        // The strip's available figure already includes these bytes, so the note ties them to it,
                        // not to the used figure.
                        SpaceFact(
                            title: Text("Cleared by macOS when needed"), figure: purgeable.byteCount,
                            note: Text("The available space includes \(purgeable.byteCount) that macOS clears when something needs the room.")
                        )
                    } else if disk.purgeable == nil {
                        SpaceFact(
                            title: Text("Cleared by macOS when needed"), figure: String(localized: "Unknown"),
                            note: Text("Peel couldn’t find out how much of the available space macOS clears by itself.")
                        )
                    }
                    let kept = snapshots.first { $0.volume == disk.snapshotVolume }
                    if let list = kept?.snapshots, !list.isEmpty {
                        SnapshotNote(snapshots: list, volume: disk.snapshotVolume)
                    } else if let kept, kept.snapshots == nil {
                        Text("Peel couldn’t list the snapshots kept on this disk, which may hold some of its space.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .wrapsInARow()
                    }
                }
            }
        }
    }
}

/// A note on the disk's local snapshots, which make up most of its purgeable space. Deleting a snapshot can't
/// be undone, so Peel explains them and never removes one.
private struct SnapshotNote: View {
    let snapshots: [LocalSnapshot]
    let volume: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("^[\(snapshots.count) snapshot](inflect: true) of this disk, kept on this disk")
                .font(.callout.weight(.semibold))
            ForEach(explanations, id: \.key) { explanation in
                Text(explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(snapshots.prefix(3)) { snapshot in
                Text(verbatim: describe(snapshot))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    // A snapshot's name is an identifier, so it is cut in the middle to keep both ends. A date or
                    // a sentence is cut at the end.
                    .truncationMode(snapshot.date == nil && snapshot.kind != .systemUpdate ? .middle : .tail)
            }
            // Per `man tmutil`, this command deletes only Time Machine's snapshots, so it is shown only when
            // there is one.
            if snapshots.contains(where: { $0.kind == .timeMachine }) {
                Text(SpaceList.deleteNote(LocalSnapshots.deleteCommand(for: volume)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(.top, 4)
    }

    /// One sentence for each kind of snapshot in the list, which can hold all three, and one more when macOS says it
    /// can't delete some of them to make room. `.other` covers any name that is neither Time Machine's nor macOS's,
    /// and `tmutil deletelocalsnapshots` doesn't delete those.
    private var explanations: [LocalizedStringResource] {
        let kinds = Set(snapshots.map(\.kind))
        var lines: [LocalizedStringResource] = []
        if kinds.contains(.timeMachine) {
            lines.append("Time Machine’s snapshots are made as it backs up, and kept for a while. macOS deletes them itself when something needs the room.")
        }
        if kinds.contains(.systemUpdate) {
            lines.append("macOS saves a snapshot before it installs an update.")
        }
        if kinds.contains(.other) {
            lines.append("Snapshots another app made, such as a backup app, are that app’s to remove, not Peel’s.")
        }
        if snapshots.contains(where: { $0.isPurgeable == false }) {
            lines.append("macOS says it can’t delete some of these to make room, so their space isn’t available until they are gone.")
        }
        return lines
    }

    private func describe(_ snapshot: LocalSnapshot) -> String {
        if let date = snapshot.date {
            return date.formatted(date: .abbreviated, time: .shortened)
        }
        if snapshot.kind == .systemUpdate {
            return String(localized: "Taken before a macOS update")
        }
        return snapshot.name
    }
}

private struct SpaceRow: View {
    let item: SpaceItem

    var body: some View {
        ToolRow(systemImage: item.category.systemImage) {
            Text(item.words.title)
                .lineLimit(2)
        } details: {
            if item.isReadOnly, !item.words.isFreedByPeel {
                if item.isRemovedByHand {
                    Text("Removed by hand in Finder")
                } else {
                    Text("Managed by its own app or tool")
                }
            }
        } trailing: {
            if let why = SpaceList.whyUnknown(of: item) {
                unknown(why: why)
            } else {
                Text(item.size.text)
                    .rowFigure()
            }
        }
    }

    /// The area's size, which reads Unknown, with why in its circled i.
    private func unknown(why: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(item.size.text)
                .rowFigure()
            InfoNote(about: Text(item.words.title), detail: why, isAlbum: false, isInRow: true)
                .beside(.subheadline)
        }
    }
}

private extension View {
    /// macOS 27 draws the text of a list row on one line unless it asks for its full height; macOS 26 wraps it.
    @ViewBuilder
    func wrapsInARow() -> some View {
        if #available(macOS 27, *) {
            fixedSize(horizontal: false, vertical: true)
        } else {
            self
        }
    }
}

/// Space while its first scan runs: the disk's strip, as tall as it was, the note about Full Disk Access where it
/// showed, then a section for each kind of area it listed last time, each row with its line of details where it had
/// one.
struct SpaceSkeleton: View {
    var body: some View {
        let strip = SkeletonShapes.part(0, of: .space, fresh: [180])
        let needsFullDiskAccess = !SkeletonShapes.part(1, of: .space, fresh: []).isEmpty
        let categories = SpaceItem.Category.allCases
        let parts = categories.indices.map {
            SkeletonShapes.part($0 + 2, of: .space, fresh: $0 == 0 ? Array(repeating: 0, count: 8) : [])
        }
        SkeletonList {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        SkeletonText("115.6 GB available")
                            .font(.title3.weight(.semibold))
                        Spacer()
                        SkeletonText("of 245.1 GB")
                            .font(.callout)
                    }
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(SkeletonInk())
                        .frame(height: 24)
                    SkeletonText("129.5 GB used")
                        .font(.subheadline)
                }
                ForEach(strip.dropFirst()) { note in
                    StripNote(kind: note.kind)
                }
            }
            .frame(height: max(0, Double(strip.first?.kind ?? 180) - 12), alignment: .top)
            .padding(.vertical, 6)
            .listRowSeparator(.hidden)
            if needsFullDiskAccess {
                FullDiskAccessOffNotice()
            }
            ForEach(categories.indices, id: \.self) { index in
                if !parts[index].isEmpty {
                    Section {
                        ForEach(parts[index], content: row)
                            .listRows()
                    } header: {
                        SkeletonText(String(localized: categories[index].title))
                    }
                }
            }
        }
        .scrollBarBelowSectionHeaders(true)
    }

    static let purgeable = 1
    static let purgeableUnknown = 2
    static let snapshots = 3
    static let snapshotsUnknown = 4
    static let appleIntelligence = 5
    /// With what the models took, from its fourth bit on.
    static let models = 6

    static func kind(of note: Int) -> Int { note & 7 }

    static var modelsLastTime: SizeTotal? {
        SkeletonShapes.part(0, of: .space, fresh: []).dropFirst().last.flatMap {
            kind(of: $0.kind) == models ? SkeletonFigure.of($0.kind >> 3) : nil
        }
    }

    /// A note under the disk's strip, in the words it has, so its lines wrap where they did.
    private struct StripNote: View {
        let kind: Int

        var body: some View {
            switch SpaceSkeleton.kind(of: kind) {
            case SpaceSkeleton.purgeable, SpaceSkeleton.purgeableUnknown:
                fact(String(localized: "Cleared by macOS when needed"), figure: SkeletonWords.size(1))
            case SpaceSkeleton.snapshots:
                SkeletonText(String(inflecting: "^[\(2) snapshot](inflect: true) of this disk, kept on this disk"))
                    .font(.callout.weight(.semibold))
                    .padding(.top, 4)
            case SpaceSkeleton.snapshotsUnknown:
                caption(String(localized: "Peel couldn’t list the snapshots kept on this disk, which may hold some of its space."))
            case SpaceSkeleton.appleIntelligence:
                VStack(alignment: .leading, spacing: 8) {
                    RowLine.divider
                    fact(String(localized: "Apple Intelligence"), figure: String(localized: "Up to \(SkeletonWords.size(1))"))
                }
            case SpaceSkeleton.models:
                VStack(alignment: .leading, spacing: 8) {
                    RowLine.divider
                    // Without its figure, which can come after the areas.
                    fact(
                        String(localized: "AI models and datasets"),
                        figure: SkeletonFigure.of(kind >> 3)?.text ?? SkeletonWords.size(2), showsFigure: false,
                        link: String(localized: "Open Developer")
                    )
                }
            default:
                EmptyView()
            }
        }

        private func caption(_ words: String) -> some View {
            SkeletonText(words)
                .font(.caption)
                .wrapsInARow()
        }

        /// A `SpaceFact` in the words it has, so its title wraps where it did.
        private func fact(_ title: String, figure: String, showsFigure: Bool = true, link: String? = nil) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                SkeletonText(title)
                    .wrapsInARow()
                InfoNote(about: Text(verbatim: title), detail: Text(verbatim: ""), isAlbum: false)
                if let link {
                    SkeletonText(link)
                        .minimumTarget()
                }
                Spacer(minLength: 8)
                SkeletonText(figure)
                    .opacity(showsFigure ? 1 : 0)
            }
            .font(.callout)
        }
    }

    private static let managed = 1
    private static let removedByHand = 2
    private static let unknown = 4
    private static let unknownWithWhy = 8

    /// An area's row, with the words its row had where they make it wrap: what manages the area and why its size
    /// isn't known.
    private func row(_ row: SkeletonRow) -> some View {
        ToolRow(systemImage: "circle") {
            SkeletonText(SkeletonWords.name(row.id))
                .lineLimit(2)
        } details: {
            if row.kind & Self.managed != 0 {
                SkeletonText(String(localized: "Managed by its own app or tool"))
            } else if row.kind & Self.removedByHand != 0 {
                SkeletonText(String(localized: "Removed by hand in Finder"))
            }
        } trailing: {
            if row.kind & Self.unknownWithWhy != 0 {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    SkeletonText(String(localized: "Unknown"))
                        .rowFigure()
                    InfoNote(about: Text(verbatim: ""), detail: Text(verbatim: ""), isAlbum: false, isInRow: true)
                        .beside(.subheadline)
                }
            } else if row.kind & Self.unknown != 0 {
                SkeletonText(String(localized: "Unknown"))
                    .rowFigure()
            } else {
                SkeletonText(SkeletonWords.size(row.id))
                    .rowFigure()
            }
        }
    }

    /// The page's shape: the disk's strip, whether the note about Full Disk Access showed, then for each kind of area,
    /// what each area's row says beside its title and under it.
    static func shape(of report: SpaceReport, strip: [Int]) -> [[Int]] {
        [strip, report.needsFullDiskAccess ? [0] : []]
            + SpaceItem.Category.allCases.map { category in
                report.items(in: category).map { item in
                    let details = !item.isReadOnly || item.words.isFreedByPeel ? 0
                        : item.isRemovedByHand ? removedByHand : managed
                    let trailing = SpaceList.whyUnknown(of: item) != nil ? unknownWithWhy
                        : item.whyUnknown != nil ? unknown : 0
                    return details | trailing
                }
            }
    }
}
