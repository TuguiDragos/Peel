import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

/// A page in a window out of sight, whose list has the keyboard focus and is sent real keys.
@MainActor
private final class KeyedPage {
    enum Key: UInt16 {
        case space = 49, left = 123, right = 124, down = 125, up = 126

        var characters: String {
            switch self {
            case .space: " "
            case .left: "\u{F702}"
            case .right: "\u{F703}"
            case .down: "\u{F701}"
            case .up: "\u{F700}"
            }
        }
    }

    let window: NSWindow

    init(_ page: some View) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 706, height: 1_300), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(rootView: page.transaction { $0.disablesAnimations = true })
    }

    var table: NSTableView? { window.views(NSTableView.self).first }

    var chosen: [Int] { table.map { Array($0.selectedRowIndexes) } ?? [] }

    /// The checkboxes of the list, from the top.
    var checkboxes: [NSButton] {
        window.views(NativeCheckbox.Host.self).map(\.button).sorted {
            $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY
        }
    }

    var checked: [Int] { checkboxes.indices.filter { checkboxes[$0].state == .on } }

    func press(_ key: Key) {
        guard let table else { return }
        window.makeFirstResponder(table)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: key == .space ? [] : [.function, .numericPad],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: key.characters, charactersIgnoringModifiers: key.characters, isARepeat: false,
                keyCode: key.rawValue
            ) else { continue }
            window.sendEvent(event)
        }
    }

    /// What the list answers AppKit, which asks before a click chooses the row it lands on.
    var lightsAClickedRow: Bool {
        guard let outline = table as? NSOutlineView, let last = outline.item(atRow: outline.numberOfRows - 1) else {
            return false
        }
        return outline.delegate?.outlineView?(outline, shouldSelectItem: last) ?? true
    }

    func settle(_ what: Comment, _ condition: () -> Bool) async throws {
        try await until(what, pause: .milliseconds(20)) {
            window.layoutIfNeeded()
            return condition()
        }
    }

    func close() { window.contentView = nil }
}

/// On every page whose rows have a checkbox, the arrow keys choose a row and Space flips its checkbox, as a click does.
@MainActor
@Suite(.holdsTheSkeletonShapes)
struct CheckboxListTests {
    private func shown(_ page: PageAtRestTests.Page, in madeUp: MadeUpPages) async throws -> KeyedPage {
        try madeUp.fillTheHome()
        let made = try await madeUp.pageOfOneThing(page)
        let keyed = KeyedPage(made.view)
        try await keyed.settle("\(page) lists its rows") { made.hasAnswer() && !keyed.checkboxes.isEmpty }
        return keyed
    }

    @Test(.untilItIsAHang, arguments: [
        PageAtRestTests.Page.developer, .project, .package, .orphans, .installers, .spaceArea, .appPage, .severalApps,
        .reset,
    ])
    func spaceFlipsTheCheckboxOfTheRowTheArrowKeysChose(page: PageAtRestTests.Page) async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        let keyed = try await shown(page, in: madeUp)
        defer { keyed.close() }
        let before = keyed.checked
        #expect(keyed.chosen.isEmpty)

        keyed.press(.down)
        try await keyed.settle("an arrow key chooses a row of \(page)") { !keyed.chosen.isEmpty }
        #expect(keyed.checked == before, "an arrow key alone selects nothing")
        keyed.press(.space)
        try await keyed.settle("Space flips the first checkbox of \(page)") {
            Set(keyed.checked).symmetricDifference(before).contains(0)
        }
        keyed.press(.space)
        try await keyed.settle("Space again puts it back") { keyed.checked == before }
    }

    @Test(.untilItIsAHang) func spaceSelectsTheFileChosenInFileSearch() async throws {
        let madeUp = try await MadeUpPages(), gate = MadeUpPages.Gate()
        defer { madeUp.forget() }
        gate.open()
        let made = madeUp.page(.fileSearch, gate: gate)
        let keyed = KeyedPage(made.view)
        defer { keyed.close() }
        try await keyed.settle("the files show") { made.hasAnswer() && !keyed.checkboxes.isEmpty }
        keyed.press(.down)
        try await keyed.settle("an arrow key chooses a file") { !keyed.chosen.isEmpty }
        keyed.press(.space)
        try await keyed.settle("Space selects it") { keyed.checked == [0] }
    }

    @Test(.untilItIsAHang, arguments: [PageAtRestTests.Page.orphans, .appPage, .severalApps])
    func aClickLightsNoRowUntilAnArrowKeyIsPressed(page: PageAtRestTests.Page) async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        let keyed = try await shown(page, in: madeUp)
        defer { keyed.close() }

        #expect(!keyed.lightsAClickedRow)
        keyed.press(.down)
        try await keyed.settle("an arrow key chooses a row") { !keyed.chosen.isEmpty }
        #expect(keyed.lightsAClickedRow)
    }

    @Test(.untilItIsAHang) func aPageAtRestTakesNoKey() async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        try madeUp.fillTheHome()
        let made = try await madeUp.pageOfOneThing(.orphans), scan = try #require(made.scan)
        let keyed = KeyedPage(made.view)
        defer { keyed.close() }
        keyed.press(.down)
        try await keyed.settle("an arrow key chooses a row") { !keyed.chosen.isEmpty }

        let work = MadeUpPages.Gate()
        let scanning = Task { await scan.run { await work.pass() } }
        try await until("the page rests", observing: { scan.saysItRuns }) { $0 }
        try await keyed.settle("its checkboxes are off") { keyed.checkboxes.allSatisfy { !$0.isEnabled } }
        keyed.press(.space)
        work.open()
        await scanning.value
        try await keyed.settle("the page is back") { keyed.checkboxes.allSatisfy(\.isEnabled) }
        #expect(keyed.checked.isEmpty)
        keyed.press(.space)
        try await keyed.settle("and takes keys again") { keyed.checked == [0] }
    }

    @Test(.untilItIsAHang) func spaceChoosesWhichCopyOfAFileStays() async throws {
        let madeUp = try await MadeUpPages(), defaults = try MadeUpDefaults()
        defer {
            madeUp.forget()
            defaults.forget()
        }
        let files = ["One", "Two"].map { name in
            DuplicateFile(
                url: URL(filePath: "/org.example/\(name)/a.jpg"), size: 200_000, reclaimableSize: 200_000,
                allocatedSize: 200_000, identity: FileIdentity(stat())
            )
        }
        let folders = ["Three", "Four"].map { name in
            DuplicateFolder(
                url: URL(filePath: "/org.example/\(name)"), fileCount: 2, size: 4_000, reclaimableSize: 4_000,
                contents: "", entries: "", neverProjects: []
            )
        }
        let group = DuplicateGroup(id: "a", files: files), folderGroup = DuplicateFolderGroup(id: "b", folders: folders)
        let duplicates = DuplicateLibrary(
            defaults: defaults.defaults,
            exclusions: ExclusionsStore(store: ExclusionStore(url: URL(filePath: "/nowhere/exclusions.json")))
        ) { _, _, _ in DuplicateScan(groups: [group], folderGroups: [folderGroup], unreadableLocations: []) }
        duplicates.startScan()
        try await until("the scan ends", observing: { duplicates.scan != nil }) { $0 }

        for page in [AnyView(DuplicateGroupView(group: group)), AnyView(DuplicateFolderGroupView(group: folderGroup))] {
            let keyed = KeyedPage(madeUp.inPeel(page.environment(duplicates)))
            defer { keyed.close() }
            try await keyed.settle("Peel suggests every copy but one") { keyed.checked == [1] }
            keyed.press(.down)
            try await keyed.settle("an arrow key chooses the first copy") { !keyed.chosen.isEmpty }
            keyed.press(.space)
            keyed.press(.down)
            keyed.press(.space)
            try await keyed.settle("the last copy that stays kept its place, and the second is out") {
                keyed.checked.isEmpty
            }
            keyed.press(.up)
            keyed.press(.space)
            try await keyed.settle("the first can go now") { keyed.checked == [0] }
        }
    }

    @Test(.untilItIsAHang) func theArrowKeysOpenAFolderOfICloudDriveAndSpaceSelectsItsDownloads() async throws {
        let madeUp = try await MadeUpPages()
        defer { madeUp.forget() }
        let files = ["Plan", "Shot"].map { name in
            CloudFile(
                url: URL(filePath: "/org.example/Docs/\(name).pdf"), name: "\(name).pdf", container: "iCloud Drive",
                size: 2_000_000, modified: nil
            )
        }
        let folder = CloudFolder(url: URL(filePath: "/org.example/Docs"), names: ["Docs"], files: files)
        let cloud = CloudLibrary(scan: { _, _, _ in CloudScan(files: files, folders: [folder]) })
        await cloud.refresh()
        let keyed = KeyedPage(madeUp.inPeel(CloudView().environment(cloud)))
        defer { keyed.close() }
        try await keyed.settle("the folder shows, closed") { keyed.checkboxes.count == 1 }

        keyed.press(.down)
        try await keyed.settle("an arrow key chooses it") { !keyed.chosen.isEmpty }
        keyed.press(.right)
        try await keyed.settle("the right arrow key opens it") { keyed.checkboxes.count == 3 }
        keyed.press(.space)
        try await keyed.settle("Space selects all of it") { keyed.checked == [0, 1, 2] }
        keyed.press(.down)
        keyed.press(.space)
        try await keyed.settle("and one of its downloads alone") { cloud.selectedURLs.count == 1 }
        keyed.press(.up)
        keyed.press(.left)
        try await keyed.settle("the left arrow key closes it") { keyed.checkboxes.count == 1 }
    }

    @Test(.untilItIsAHang) func spaceSelectsOneItemOfARemovalToPutBack() async throws {
        let madeUp = try await MadeUpPages(), defaults = try MadeUpDefaults()
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer {
            madeUp.forget()
            defaults.forget()
            try? FileManager.default.removeItem(at: folder)
        }
        let trash = folder.appending(path: "Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let history = RemovalHistoryStore(
            log: RemovalLog(url: folder.appending(path: "removals.json")),
            refusals: RefusalLog(url: folder.appending(path: "refusals.json")),
            knowsTheExclusions: { true }, defaults: defaults.defaults
        )
        let items = ["One", "Two"].map {
            TrashedItem(originalURL: folder.appending(path: $0), trashedURL: trash.appending(path: $0), date: .now)
        }
        for item in items { try Data().write(to: item.trashedURL) }
        var removal = RemovalInProgress()
        await history.record(
            TrashResult(trashed: items),
            part: RemovalPart(source: "Example", sourceKey: nil, tool: Tool.developer.rawValue), sizes: [:], in: &removal
        )
        await history.finish(removal)
        await history.load()
        let batch = try #require(history.batches.first)

        let keyed = KeyedPage(madeUp.inPeel(HistoryDetailView(batch: batch), history: history))
        defer { keyed.close() }
        try await keyed.settle("the page lists what moved") { keyed.checkboxes.count == 2 }
        keyed.press(.down)
        try await keyed.settle("an arrow key chooses an item") { !keyed.chosen.isEmpty }
        keyed.press(.down)
        keyed.press(.space)
        try await keyed.settle("Space selects the second") { history.selectedIDs == [batch.records[1].id] }
    }
}
