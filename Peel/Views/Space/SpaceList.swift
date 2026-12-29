import PeelCore
import SwiftUI

struct SpaceList: View {
    static func deleteNote(_ command: String) -> LocalizedStringResource {
        "Peel does not remove snapshots, since a deleted one cannot be put back. `\(command)` deletes Time Machine snapshots, if you are sure."
    }

    /// For the circled i beside an unknown size. The note above the list says it for an area macOS keeps closed.
    static func whyUnknown(of item: SpaceItem) -> Text? {
        switch item.whyUnknown {
        case .ranOutOfTime: Text("Peel stopped measuring after ^[\(Int(FileSize.budget)) second](inflect: true).")
        case .couldNotBeRead: Text("Peel could not read all of it.")
        case .needsFullDiskAccess, .staysClosedWithFullDiskAccess, nil: nil
        }
    }

    static func sentence(for growth: SpaceGrowth.Growth) -> LocalizedStringResource {
        let day = Date.FormatStyle.dateTime.day().month(.abbreviated)
        let isThisYear = Calendar.current.isDate(growth.since, equalTo: .now, toGranularity: .year)
        return "Grew \(growth.bytes.byteCount) since \(growth.since.formatted(isThisYear ? day : day.year()))"
    }

    @Environment(SpaceLibrary.self) private var space
    @Environment(HelperModel.self) private var helper
    @State private var searchText = ""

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
                strip
                    .listRowSeparator(.hidden)
                ClosedPlacesNotice(
                    needsFullDiskAccess: report.needsFullDiskAccess,
                    staysClosed: report.staysClosedWithFullDiskAccess
                )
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
                                SpaceRow(item: item, growth: space.growth.growth(of: item.id))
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
            scan: space.scanRun, rows: space.report.map { Self.rows(of: $0, strip: strip) }
        ) {
            EmptyView()
        } skeleton: {
            SpaceSkeleton()
        }
        .rowsAtLeast(44)
        .remembersSkeletonShape(of: .space) {
            space.report.map { SpaceSkeleton.shape(of: $0, growth: space.growth, strip: strip) }
        }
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
                RescanButton(isDisabled: space.isRemoving, scan: space.scanRun) {
                    Task { await space.listSnapshots() }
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
            Task { await space.listSnapshots() }
        }
        .task { await space.listSnapshots() }
        .task(id: space.scansShown) { await space.askAgainForWhatRanOutOfTime() }
        .rescanOnExclusionChange("SpaceList") { await space.refresh() }
        .rescanAfterPutBack(.space) { await space.refresh() }
    }

    /// The areas and the notes that stand over them, each by its kind and never by its figure, so the column fades when
    /// one comes or goes.
    static func rows(of report: SpaceReport, strip: DiskStrip) -> [AnyHashable] {
        [AnyHashable(strip.notes), AnyHashable(closedPlaces(in: report))] + report.items.map { AnyHashable($0.id) }
    }

    static func closedPlaces(in report: SpaceReport) -> [Int] {
        ClosedPlacesNotice.shape(
            needsFullDiskAccess: report.needsFullDiskAccess, staysClosed: report.staysClosedWithFullDiskAccess
        )
    }

    private var strip: DiskStrip {
        let appleIntelligence: Int64? = if #available(macOS 27, *), space.appleIntelligenceIsOn {
            AppleIntelligence.onThisMac
        } else {
            nil
        }
        return DiskStrip(
            disks: space.disks, snapshots: space.snapshots, appleIntelligence: appleIntelligence,
            hasModels: space.hasModels, models: space.models,
            modelsLastTime: space.models == nil ? SpaceSkeleton.modelsLastTime : nil,
            aboutModels: space.models.map(modelsLine)
        )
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
                }).joinedAsSentences())
        }
    }
}

/// The strip at the head of the page: each disk, then how much Apple Intelligence can keep on this Mac while it is on,
/// and what the AI models the Developer page lists take, whose size can come after the rest.
struct DiskStrip: View {
    let disks: [DiskSpace]
    let snapshots: [DiskSnapshots]
    var appleIntelligence: Int64?
    var hasModels = false
    var models: SizeTotal?
    var modelsLastTime: SizeTotal?
    var aboutModels: Text?

    /// Which notes it holds, by their kinds alone.
    var notes: [Int] {
        var kinds = [appleIntelligence == nil ? 0 : 1, hasModels ? 1 : 0]
        for disk in disks {
            let listed = snapshots.first { $0.volume == disk.snapshotVolume }
            kinds.append(disk.purgeable.map { $0 > 0 ? 1 : 0 } ?? 2)
            kinds.append(listed.map { $0.snapshots.map { $0.isEmpty ? 0 : 1 } ?? 2 } ?? 0)
        }
        return kinds
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DiskBands(disks: disks, snapshots: snapshots)
            if let size = appleIntelligence {
                RowLine.divider
                SpaceFact(
                    title: Text("Apple Intelligence"), figure: String(localized: "Up to \(size.byteCount)"),
                    note: Text("Apple Intelligence can keep up to \(size.byteCount) on this Mac, by Apple’s figure."),
                    link: Links.appleIntelligenceGuide,
                    linkTitle: String(localized: "How to Turn Off Apple Intelligence Features, in the Mac User Guide")
                )
            }
            if hasModels {
                RowLine.divider
                ModelsFact(models: models, lastTime: modelsLastTime, note: aboutModels)
            }
        }
        .padding(.vertical, 6)
    }
}

/// The line on the AI models and datasets. When it comes before their size it keeps the room of what they took last
/// time, or of the widest a size gets, and the column fades in once for a size that needs more.
struct ModelsFact: View {
    private let models: SizeTotal?
    private let note: Text?
    @State private var room: SizeTotal?

    init(models: SizeTotal?, lastTime: SizeTotal?, note: Text?) {
        self.models = models
        self.note = note
        _room = State(initialValue: models == nil ? lastTime ?? SizeTotal([888_880_000_000]) : nil)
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
                    .barInSkeleton()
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
                .barInSkeleton()
                .wrapsInARow()
            InfoNote(about: title, detail: note, link: link, linkTitle: linkTitle, isAlbum: false)
            leads
            Spacer(minLength: 8)
            ZStack(alignment: .trailingFirstTextBaseline) {
                if let room {
                    Text(verbatim: room)
                        .unredacted()
                        .hidden()
                }
                Text(verbatim: figure ?? "")
                    .barInSkeleton()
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
                            .barInSkeleton()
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
                            .barInSkeleton()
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
                .barInSkeleton()
                .font(.callout.weight(.semibold))
            ForEach(explanations, id: \.key) { explanation in
                Text(explanation)
                    .barInSkeleton()
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(snapshots.prefix(3)) { snapshot in
                Text(verbatim: describe(snapshot))
                    .barInSkeleton()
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
                    .barInSkeleton()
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
    let growth: SpaceGrowth.Growth?

    var body: some View {
        ToolRow(systemImage: item.category.systemImage) {
            Text(item.words.title)
                .lineLimit(2)
        } details: {
            if let growth {
                Text(SpaceList.sentence(for: growth))
            }
            if item.isReadOnly, !item.isFreedByPeel {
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

/// Space while its first scan runs, as it was last time: the strip of the disk with its notes, the note about closed
/// places, then a section for each kind of area.
private struct SpaceSkeleton: View {
    var body: some View {
        let categories = SpaceItem.Category.allCases
        let parts = categories.indices.map {
            SkeletonShapes.part($0 + 2, of: .space, fresh: $0 == 0 ? Array(repeating: 0, count: 8) : [])
        }
        SkeletonList {
            let disks = categories.count + 3
            Self.strip(disks: SkeletonShapes.parts(from: disks, of: .space, fresh: [[0]]))
                .listRowSeparator(.hidden)
            ClosedPlacesNotice(shape: SkeletonShapes.part(1, of: .space, fresh: []))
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
            NotSearchedSkeleton(places: SkeletonShapes.part(categories.count + 2, of: .space, fresh: [])) {
                ToolRow(systemImage: "link") {
                    NotSearched.SkeletonName()
                } details: {
                    NotSearched.SkeletonDetails()
                } trailing: {
                    ShowInFinderButton(url: SkeletonWords.folder)
                }
            }
        }
        .scrollBarBelowSectionHeaders(true)
    }

    private static let clearsAnUnknownSize = -1

    /// What is kept of a disk: the figure macOS clears, 0 for none, how many snapshots it had, -1 when not listed,
    /// whether one of them cannot be cleared, then the kind of each one the strip tells of.
    private static func kept(of disk: DiskSpace, in strip: DiskStrip) -> [Int] {
        let clears = disk.purgeable.map { size in
            size > 0 ? SkeletonFigure.kept(SizeTotal(known: size, isComplete: true)) : 0
        } ?? clearsAnUnknownSize
        guard let listed = strip.snapshots.first(where: { $0.volume == disk.snapshotVolume }) else { return [clears] }
        guard let snapshots = listed.snapshots else { return [clears, -1] }
        // The first three have a line each, and every kind a sentence.
        let told = snapshots.enumerated().filter { index, snapshot in
            index < 3 || !snapshots.prefix(index).contains { $0.kind == snapshot.kind }
        }
        let staysUntilDeleted = snapshots.contains { $0.isPurgeable == false } ? 1 : 0
        return [clears, snapshots.count, staysUntilDeleted] + told.map { _, snapshot in
            (kinds.firstIndex(of: snapshot.kind) ?? 0) << 1 | (snapshot.date == nil ? 0 : 1)
        }
    }

    private static let kinds: [LocalSnapshot.Kind] = [.timeMachine, .systemUpdate, .other]

    /// The strip with the facts and the notes it had, so its words wrap where they did.
    private static func strip(disks kept: [[Int]]) -> DiskStrip {
        // The startup disk comes first, and its path is in the command its note gives.
        let volumes = kept.indices.map { $0 == 0 ? LocalSnapshots.volume : "/Volumes/\($0)" }
        let disks = zip(volumes, kept).map { volume, disk in
            DiskSpace(
                storage: DeviceInfo.Storage(total: 245_100_000_000, free: 115_600_000_000),
                purgeable: disk.first == clearsAnUnknownSize ? nil : disk.first.flatMap(SkeletonFigure.of)?.known ?? 0,
                name: "Macintosh HD",
                snapshotVolume: volume
            )
        }
        let snapshots = zip(volumes, kept).compactMap { volume, disk -> DiskSnapshots? in
            guard disk.count > 1 else { return nil }
            guard disk[1] >= 0 else { return DiskSnapshots(volume: volume, snapshots: nil) }
            let told = disk.dropFirst(3)
                + Array(repeating: disk.dropFirst(3).first ?? 0, count: max(0, disk[1] + 3 - disk.count))
            return DiskSnapshots(volume: volume, snapshots: told.enumerated().map { index, snapshot in
                LocalSnapshot(
                    name: "com.example.snapshot.\(index)", kind: kinds[min(snapshot >> 1, kinds.count - 1)],
                    date: snapshot & 1 == 1 ? .now : nil, isPurgeable: disk[2] == 1 ? false : nil
                )
            })
        }
        let facts = SkeletonShapes.part(0, of: .space, fresh: []).map(\.kind)
        return DiskStrip(
            disks: disks, snapshots: snapshots, appleIntelligence: facts.first == 1 ? 8_000_000_000 : nil,
            hasModels: facts.dropFirst().first == 1, modelsLastTime: modelsLastTime
        )
    }

    static var modelsLastTime: SizeTotal? {
        SkeletonShapes.part(0, of: .space, fresh: []).last.flatMap { SkeletonFigure.of($0.kind) }
    }

    private static let managed = 1
    private static let removedByHand = 2
    private static let unknown = 4
    private static let unknownWithWhy = 8
    private static let grew = 1 << 12

    /// The row of an area, with the words that can make it wrap: its title, what manages it, and that its size is not
    /// known.
    private func row(_ row: SkeletonRow) -> some View {
        let area = (row.kind >> 4 & 255) - 1, ids = SpaceInventory.definitionIdentifiers
        return ToolRow(systemImage: "circle") {
            SkeletonTitle(
                title: ids.indices.contains(area) ? SpaceItem.words(for: ids[area])?.title : nil, index: row.index
            )
        } details: {
            if row.kind & Self.grew != 0 {
                SkeletonText(String(localized: SpaceList.sentence(for: .init(bytes: 888_800_000, since: .now))))
            }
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
                SkeletonText(SkeletonFigure.of(row.kind >> 13)?.text ?? SkeletonWords.size(row.index))
                    .rowFigure()
            }
        }
    }

    /// The shape of the page: the facts under the disks, the note about closed places, which areas of each kind it has
    /// and what their rows say, the folders kept elsewhere, then each disk.
    static func shape(of report: SpaceReport, growth: SpaceGrowth, strip: DiskStrip) -> [[Int]] {
        [
            [
                strip.appleIntelligence == nil ? 0 : 1, strip.hasModels ? 1 : 0,
                SkeletonFigure.kept(strip.models ?? strip.modelsLastTime),
            ],
            SpaceList.closedPlaces(in: report),
        ]
            + SpaceItem.Category.allCases.map { category in
                report.items(in: category).map { item in
                    let details = !item.isReadOnly || item.isFreedByPeel ? 0
                        : item.isRemovedByHand ? removedByHand : managed
                    let trailing = SpaceList.whyUnknown(of: item) != nil ? unknownWithWhy
                        : item.whyUnknown != nil ? unknown : 0
                    let area = SpaceInventory.definitionIdentifiers.firstIndex(of: item.id).map { $0 + 1 } ?? 0
                    return details | trailing | area << 4 | (growth.growth(of: item.id) == nil ? 0 : grew)
                        | SkeletonFigure.kept(item.size) << 13
                }
            } + [Array(repeating: 0, count: report.keptElsewhere.count)] + strip.disks.map { kept(of: $0, in: strip) }
    }
}
