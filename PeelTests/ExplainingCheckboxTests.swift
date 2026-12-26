import AppKit
import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

/// A click on a box that says why opens a popover, which a test never opens: a popover is a window on the screen.
@MainActor
struct ExplainingCheckboxTests {
    private final class Rows: RowSelection {
        var selectedURLs: Set<URL> = []
        func select(_ selection: Set<URL>) { selectedURLs = selection }
    }

    private final class Count {
        var value = 0
    }

    private final class Flag {
        var isOn = false
    }

    private struct Shown {
        let window: NSWindow
        let box: NSButton
    }

    private static let whyNot = ExplainingCheckbox.WhyNot(heading: "Left alone", detail: "Peel never removes that.")

    @Test func aClickOnABoxThatCannotChangeExplainsAndChangesNothing() {
        let flag = Flag()
        let explained = Count()
        let clicked = ExplainingCheckbox.clicked(
            Binding(get: { flag.isOn }, set: { flag.isOn = $0 }), whyNot: Self.whyNot
        ) { explained.value += 1 }

        clicked.wrappedValue = true

        #expect(!flag.isOn)
        #expect(explained.value == 1)
    }

    @Test func aClickOnABoxThatCanChangeChangesIt() {
        let flag = Flag()
        let explained = Count()
        let clicked = ExplainingCheckbox.clicked(Binding(get: { flag.isOn }, set: { flag.isOn = $0 }), whyNot: nil) {
            explained.value += 1
        }

        clicked.wrappedValue = true

        #expect(flag.isOn)
        #expect(explained.value == 0)
    }

    @Test func voiceOverHearsTheNote() async throws {
        let shown = try await Self.show(ExplainingCheckbox(isOn: .constant(false), label: "Thing", whyNot: Self.whyNot))

        #expect(shown.box.isEnabled)
        #expect(shown.box.accessibilityHelp() == "Left alone. Peel never removes that.")
        #expect(ExplainingCheckbox.WhyNot(heading: "Left alone", detail: "").spoken == "Left alone")
    }

    @Test func anOrphanGroupWholeLeftAloneSaysWhatItsPageSays() {
        var container = OrphanItem(
            url: URL(filePath: "/Users/me/Library/Containers/org.example.tide"), kind: .containers, size: 10,
            modificationDate: nil, requiresPrivileges: false
        )
        container.heldBack = .holdsDocuments
        let group = OrphanGroup(identifier: "org.example.tide", items: [container])

        let why = OrphanGroupRow.whyNothingCanBeSelected(in: group)

        #expect(why.heading == group.title)
        #expect(why.detail == OrphanDetailView.whyNothingMoves(in: group))
        #expect(why.symbol == "hand.raised")
    }

    @Test func anAppNoPageMovesShowsWhyInPlaceOfItsBox() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = try MadeUpDefaults()
        defer { defaults.forget() }
        let library = AppLibrary(
            defaults: defaults.defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "notes.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )
        let app = InstalledApp(
            url: URL(filePath: "/org.example/Hxe.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.hxe", name: "Hxe"
        )
        func row(canBePicked: Bool) -> AppRow {
            AppRow(
                library: library, app: app, updateStatus: nil, size: 4_000, isUnmeasured: false, sharesStorage: false,
                teamChange: nil, sort: .name, hasUpdate: false, isPicked: false, canBePicked: canBePicked,
                isExcluded: false
            )
        }
        let pickable = try await Self.laidOut(row(canBePicked: true))
        let host = try await Self.laidOut(row(canBePicked: false))

        #expect(Self.checkbox(in: pickable) != nil, "the same wait shows the box of an app a page moves")
        #expect(Self.checkbox(in: host) == nil, "an app no page moves kept its checkbox")
        #expect(AppRow.whyNotPicked("Hxe").symbol == "hand.raised")
        #expect(AppRow.whyNotPicked("Hxe").spoken == "Hxe. " + String(
            localized: "Peel does not remove this app with others. Its page says how it is removed."
        ))
    }

    @Test(arguments: [RowThatStays.needsTheHelper, .excluded, .leftAlone])
    func aRemovalRowThatStaysShowsWhyInPlaceOfItsBox(row kind: RowThatStays) async throws {
        let row = RemovalRow(
            url: URL(filePath: "/Library/Logs/org.example.tide"), icon: .symbol("doc"),
            detail: kind == .leftAlone ? "Why it stays." : nil, size: 4_000,
            isLocked: kind == .needsTheHelper, isExcluded: kind == .excluded, isLeftAlone: kind == .leftAlone,
            selection: Rows(), isSelected: false
        )
        let movable = RemovalRow(
            url: URL(filePath: "/Library/Logs/org.example.tide"), icon: .symbol("doc"), detail: nil, size: 4_000,
            selection: Rows(), isSelected: false
        )
        let shown = try await Self.laidOut(movable, width: 720)
        let host = try await Self.laidOut(row, width: 720)

        #expect(Self.checkbox(in: shown) != nil, "the same wait shows the box of a row that can go")
        #expect(Self.checkbox(in: host) == nil, "a row that stays kept its checkbox")
        let symbol = switch kind {
        case .needsTheHelper: "lock.fill"
        case .excluded: "hand.raised.fill"
        case .leftAlone: "hand.raised"
        }
        #expect(row.whyNot?.symbol == symbol)
        let spoken = switch kind {
        case .needsTheHelper:
            String(localized: "Needs administrator access") + ". " + String(
                localized: "It needs administrator access, which the Peel helper provides. Settings > Helper says what the helper needs."
            )
        case .excluded: String(localized: "Excluded in Settings")
        case .leftAlone: String(localized: "Left alone") + ". Why it stays."
        }
        #expect(row.whyNot?.spoken == spoken)
    }

    @Test func theSymbolOfARowThatStaysSaysTheReasonOfItsPage() {
        func row(detail: LocalizedStringResource?, warning: String?, isExcluded: Bool = false) -> RemovalRow {
            RemovalRow(
                url: URL(filePath: "/org.example/Hxe.plist"), icon: .symbol("doc"), detail: detail, warning: warning,
                size: 4_000, isExcluded: isExcluded, isLeftAlone: !isExcluded, selection: Rows(), isSelected: false
            )
        }

        let warned = row(detail: "Matches the app’s identifier", warning: "Left alone: run `hxe stop` first.").whyNot
        #expect(warned?.heading == "Hxe.plist" && warned?.detail == "Left alone: run hxe stop first.")
        let explained = row(detail: "It is part of macOS.", warning: nil).whyNot
        #expect(explained?.heading == String(localized: "Left alone") && explained?.detail == "It is part of macOS.")
        let excluded = row(detail: "Matches the app’s identifier", warning: nil, isExcluded: true).whyNot
        #expect(excluded?.spoken == String(localized: "Excluded in Settings"))
    }

    enum RowThatStays: CaseIterable, Sendable {
        case needsTheHelper
        case excluded
        case leftAlone
    }

    @Test func aHistoryRecordOutOfTheTrashShowsWhyInPlaceOfItsBox() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = RemovalHistoryStore(
            log: RemovalLog(url: folder.appending(path: "removals.json")),
            refusals: RefusalLog(url: folder.appending(path: "refusals.json")),
            knowsTheExclusions: { true }
        )
        let item = TrashedItem(
            originalURL: URL(filePath: "/org.example/Thing"), trashedURL: URL(filePath: "/org.example/.Trash/Thing"),
            date: .now
        )
        let record = RemovalRecord(
            batch: UUID(), item: item, size: 303_000, source: "Example", tool: Tool.developer.rawValue
        )
        let inTrash = try await Self.show(
            HistoryRecordRow(history: history, record: record, place: .inTrash, failure: nil, isSelected: false)
        )
        let stillInTrash = try await Self.laidOut(
            HistoryRecordRow(history: history, record: record, place: .inTrash, failure: nil, isSelected: false)
        )
        let gone = try await Self.laidOut(
            HistoryRecordRow(history: history, record: record, place: .gone, failure: nil, isSelected: false)
        )
        let away = try await Self.laidOut(HistoryRecordRow(
            history: history, record: record, place: .onADiskThatIsAway, failure: nil, isSelected: false
        ))

        #expect(inTrash.box.isEnabled)
        #expect(Self.checkbox(in: stillInTrash) != nil, "the same wait shows the box of a record in the Trash")
        #expect(Self.checkbox(in: gone) == nil && Self.checkbox(in: away) == nil)
        #expect(HistoryRecordRow.whyNot(at: .inTrash) == nil)
        #expect(HistoryRecordRow.whyNot(at: .gone)?.symbol == "trash.slash.fill")
        #expect(HistoryRecordRow.whyNot(at: .gone)?.spoken == String(localized: "No longer in the Trash") + ". "
            + String(localized: "It is no longer in the Trash, so there is nothing to put back."))
        #expect(HistoryRecordRow.whyNot(at: .onADiskThatIsAway)?.spoken
            == String(localized: "On a disk that isn’t connected"))
    }

    @Test func theSymbolOfWhyTakesTheBoxsPlaceAtItsSize() async throws {
        let why = ExplainingCheckbox.WhyNot(heading: "Left alone", detail: "Peel never removes that.", symbol: "hand.raised")
        let symbol = ExplainingCheckbox(isOn: .constant(false), label: "Thing", whyNot: why)
        let box = ExplainingCheckbox(isOn: .constant(false), label: "Thing")

        #expect(Self.checkbox(in: try await Self.laidOut(symbol)) == nil)
        #expect(Self.checkbox(in: try await Self.laidOut(box)) != nil)
        let size = try await OwnSize.of(symbol)
        #expect(size == NativeCheckbox.size(at: .regular))
        #expect(try await OwnSize.of(box) == size)
    }

    @Test func theSymbolOfWhyTakesClicksAcrossTheSmallestTargetOfAControl() {
        for controlSize in [NSControl.ControlSize.mini, .small, .regular, .large] {
            let box = NativeCheckbox.size(at: controlSize)
            let missing = MinimumTarget.missing(from: box)

            #expect(box.width < MinimumTarget.side && box.height < MinimumTarget.side)
            #expect(box.width + missing.width == MinimumTarget.side)
            #expect(box.height + missing.height == MinimumTarget.side)
        }
        #expect(MinimumTarget.missing(from: CGSize(width: 30, height: 24)) == .zero)
    }

    @Test func theCopyDuplicatesKeepsHasItsBoxLitAndSaysWhy() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Copy.txt")
        try Data("copy".utf8).write(to: url)
        let identity = try #require(FileIdentity.of(url))
        let defaults = try MadeUpDefaults()
        defer { defaults.forget() }
        let copy = DuplicateFile(
            url: url, size: 210_000, reclaimableSize: 210_000, allocatedSize: 212_992, identity: identity
        )
        let other = DuplicateFile(
            url: folder.appending(path: "Other.txt"), size: 210_000, reclaimableSize: 210_000, allocatedSize: 212_992,
            identity: identity
        )
        let row = DuplicateFileRow(
            duplicates: DuplicateLibrary(defaults: defaults.defaults), preview: QuickLookTarget(), file: copy,
            group: DuplicateGroup(id: "org.example", files: [copy, other]), isSelected: false,
            canChangeSelection: false
        )
        let shown = try await Self.show(row, width: 560)

        #expect(shown.box.isEnabled)
        #expect(shown.box.accessibilityHelp() == "Copy.txt. " + String(localized: "Peel always keeps at least one copy."))
    }

    @Test(arguments: [
        (HoldBack.inAFolderYouKeep, nil, "pin"), (.holdsWhatAToolKeeps, .developerTool("LM Studio"), "hammer"),
        (.holdsWhatAToolKeeps, .app(.obsidian), "square.grid.2x2"), (.locked, nil, "lock"),
    ] as [(HoldBack, CopyKeeper?, String)])
    func aCopyThatStaysShowsWhyInPlaceOfItsBox(reason: HoldBack, keeper: CopyKeeper?, symbol: String) async throws {
        let defaults = try MadeUpDefaults()
        defer { defaults.forget() }
        func row(_ heldBack: HoldBack?) -> DuplicateFileRow {
            let copies = [heldBack, nil].enumerated().map { index, heldBack in
                DuplicateFile(
                    url: URL(filePath: "/org.example/\(index)/Copy.txt"), size: 210_000, reclaimableSize: 210_000,
                    allocatedSize: 212_992, identity: FileIdentity(stat()), heldBack: heldBack, keptBy: keeper
                )
            }
            return DuplicateFileRow(
                duplicates: DuplicateLibrary(defaults: defaults.defaults), preview: QuickLookTarget(), file: copies[0],
                group: DuplicateGroup(id: "org.example", files: copies), isSelected: false, canChangeSelection: true
            )
        }
        let movable = try await Self.laidOut(row(nil), width: 560)
        let staying = try await Self.laidOut(row(reason), width: 560)

        #expect(Self.checkbox(in: movable) != nil, "the same wait shows the box of a copy that can go")
        #expect(Self.checkbox(in: staying) == nil)
        #expect(row(reason).whyNot?.symbol == symbol)
        let why = String(localized: reason.explanation(keptBy: keeper?.name))
        #expect(row(reason).whyNot?.spoken == String(localized: "Stays") + ". " + why)
    }

    @Test func aFolderThatStaysShowsWhyInPlaceOfItsBox() async throws {
        let defaults = try MadeUpDefaults()
        defer { defaults.forget() }
        func row(_ heldBack: HoldBack?) -> DuplicateFolderRow {
            let folders = [heldBack, nil].enumerated().map { index, heldBack in
                DuplicateFolder(
                    url: URL(filePath: "/org.example/\(index)/Hxe"), fileCount: 2, size: 4_000, reclaimableSize: 4_000,
                    contents: "", entries: "", neverProjects: [], heldBack: heldBack
                )
            }
            return DuplicateFolderRow(
                duplicates: DuplicateLibrary(defaults: defaults.defaults), folder: folders[0],
                group: DuplicateFolderGroup(id: "org.example", folders: folders), isSelected: false,
                canChangeSelection: true
            )
        }
        let movable = try await Self.laidOut(row(nil), width: 560)
        let staying = try await Self.laidOut(row(.locked), width: 560)

        #expect(Self.checkbox(in: movable) != nil, "the same wait shows the box of a folder that can go")
        #expect(Self.checkbox(in: staying) == nil)
        #expect(row(.locked).whyNot?.symbol == "lock")
        #expect(row(.locked).whyNot?.spoken
            == String(localized: "Stays") + ". " + String(localized: HoldBack.locked.explanation))
    }

    @Test func theFolderDuplicatesKeepsHasItsBoxLitAndSaysWhy() async throws {
        let defaults = try MadeUpDefaults()
        defer { defaults.forget() }
        let folders = ["Hxe", "Hxf"].map { name in
            DuplicateFolder(
                url: URL(filePath: "/org.example/\(name)"), fileCount: 2, size: 4_000, reclaimableSize: 4_000,
                contents: "", entries: "", neverProjects: []
            )
        }
        let row = DuplicateFolderRow(
            duplicates: DuplicateLibrary(defaults: defaults.defaults), folder: folders[0],
            group: DuplicateFolderGroup(id: "org.example", folders: folders), isSelected: false,
            canChangeSelection: false
        )
        let shown = try await Self.show(row, width: 560)

        #expect(shown.box.isEnabled)
        #expect(shown.box.accessibilityHelp() == "Hxe. " + String(localized: "Peel always keeps at least one copy."))
    }

    @Test func anICloudFolderPeelRecommendsNothingOfAsksBeforeItSelects() async throws {
        let file = URL(filePath: "/Users/me/Library/Mobile Documents/com~apple~CloudDocs/Hxe/Docs/Notes.txt")
        let rows = Rows()
        let asked = Count()
        let row = CloudFolderRow(
            folder: CloudFolder(url: URL(filePath: "/org.example/Hxe"), names: ["Hxe", "Docs"], files: []),
            rows: SelectableRows(rows: [file], selectable: [file], recommended: []), isOpen: false, isFirst: true,
            selection: rows, ask: { asked.value += 1 }, toggleOpen: {}
        )
        let shown = try await Self.show(row, width: 560)

        #expect(shown.box.isEnabled)
        shown.box.performClick(nil)
        #expect(asked.value == 1)
        #expect(rows.selectedURLs.isEmpty)
    }

    @Test func theTimeMachineCheckboxIsOffOnlyWhileAChangeRuns() async throws {
        let cannotMark = try await Self.show(
            ProjectDetailView.backupsCheckbox(isOn: .constant(false), canMark: false, othersNote: nil)
        )
        let changing = try await Self.show(
            ProjectDetailView.backupsCheckbox(isOn: .constant(false), canMark: false, isChanging: true, othersNote: nil)
        )

        #expect(cannotMark.box.isEnabled)
        #expect(cannotMark.box.accessibilityHelp() == String(localized: "Leave these out of Time Machine") + ". "
            + String(localized: ProjectDetailView.backupsNote))
        #expect(!changing.box.isEnabled)
    }

    /// `ImageRenderer` draws AppKit's checkbox only as a placeholder, so the row is laid out in a window, never shown.
    private static func show(_ view: some View, width: CGFloat = 480) async throws -> Shown {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 120), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        let host = NSHostingView(rootView: view.frame(width: width, height: 120, alignment: .top))
        window.contentView = host
        try await until("the checkbox is laid out", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return checkbox(in: host) != nil
        }
        return Shown(window: window, box: try #require(checkbox(in: host)))
    }

    /// A view laid out in a window, never shown, for a test that asks whether it holds a checkbox.
    private static func laidOut(_ view: some View, width: CGFloat = 480) async throws -> NSHostingView<some View> {
        let laid = Flag()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 120), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        let host = NSHostingView(
            rootView: view.frame(width: width, height: 120, alignment: .top)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in laid.isOn = true }
        )
        window.contentView = host
        try await until("the row is laid out", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return laid.isOn
        }
        return host
    }

    private static func checkbox(in view: NSView) -> NSButton? {
        for subview in view.subviews {
            if let button = subview as? RowCheckboxButton { return button }
            if let found = checkbox(in: subview) { return found }
        }
        return nil
    }
}
