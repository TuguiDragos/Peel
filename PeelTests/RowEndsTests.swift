import AppKit
import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct RowEndsTests {
    private final class Rows: RowSelection {
        var selectedURLs: Set<URL> = []
    }

    @Test func theKindTheSizeAndTheNoteOfARemovalRowSitOnTheMiddleOfItsLines() throws {
        let row = RemovalRow(
            url: URL(filePath: "/org.example/Thing"), folder: "Inside a folder listed above", icon: .symbol("folder"),
            detail: "Why it is listed.", kind: "Application Support", size: 4_000, selection: Rows(), isSelected: false
        )
        try Self.expectTheEndOnTheMiddle(of: row, width: 720, ends: 3)
    }

    @available(macOS 27, *)
    @Test func theNoteOfARemovalRowTooNarrowForItsColumnsSitsBesideItsSize() throws {
        let row = RemovalRow(
            url: URL(filePath: "/org.example/Thing"), icon: .symbol("folder"), detail: "Why it is listed.",
            kind: "Caches", size: 4_000, selection: Rows(), isSelected: false
        )
        let runs = Ink.runs(of: row, width: 300)
        let words = try #require(Self.words(in: runs), "\(runs)")
        let ends = runs.filter { $0.minX >= words.maxX }
        try #require(ends.count == 2, "\(runs)")
        #expect(ends[0].midY > words.midY, "the size is not under the path: \(runs)")
        #expect(abs(ends[1].midY - ends[0].midY) <= Self.tolerance, "\(runs)")
    }

    @Test func theSizeOfAHistoryRecordSitsOnTheMiddleOfItsLines() throws {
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
            batch: UUID(), item: item, size: 303_000, source: "Example", tool: Tool.developer.rawValue,
            sharedStorage: true
        )
        let row = HistoryRecordRow(history: history, record: record, place: .inTrash, failure: nil, isSelected: false)
        try Self.expectTheEndOnTheMiddle(of: row, width: 520, ends: 1)
    }

    @Test func aHistoryRecordWithNoNotesTakesOneLineWhereverItIs() throws {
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
        for place in [RecordPlace.inTrash, .gone, .onADiskThatIsAway, .notKnown] {
            let row = HistoryRecordRow(history: history, record: record, place: place, failure: nil, isSelected: false)
            let runs = Ink.runs(of: row, width: 520)
            let words = try #require(Self.words(in: runs), "\(place): \(runs)")
            #expect(words.height <= 18, "\(place) takes more than one line: \(runs)")
        }
    }

    @Test func theShowInFinderButtonOfARefusalSitsOnTheMiddleOfItsLines() throws {
        let failure = TrashFailure(url: URL(filePath: "/org.example/Thing"), reason: .locked)
        let record = RefusalRecord(failure: failure, source: "Example", tool: Tool.developer.rawValue)
        let row = RefusalRecordRow(record: record, isExcluded: false, isStillThere: true)
        try Self.expectTheEndOnTheMiddle(of: row, width: 300, ends: 1)
    }

    @Test func theSizeOfADeviceBackupSitsOnTheMiddleOfItsLines() throws {
        let item = InstallerItem(
            url: URL(filePath: "/org.example/Backup"), kind: .deviceBackup, name: "Example iPhone",
            size: 5_000_000_000, date: .now, installedApp: nil, isReadOnly: true, notes: [.encrypted]
        )
        try Self.expectTheEndOnTheMiddle(of: BackupRow(item: item, isFirst: true), width: 520, ends: 1)
    }

    @Test func theBadgeTheSizeAndTheButtonOfACopySitOnTheMiddleOfItsLines() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Copy.txt")
        try Data("copy".utf8).write(to: url)
        let identity = try #require(FileIdentity.of(url))
        let defaults = try MadeUpDefaults()
        defer { defaults.forget() }
        let copy = DuplicateFile(
            url: url, size: 210_000, reclaimableSize: 210_000, allocatedSize: 212_992, identity: identity,
            heldBack: .inTheCloud
        )
        let other = DuplicateFile(
            url: folder.appending(path: "Other.txt"), size: 210_000, reclaimableSize: 210_000, allocatedSize: 212_992,
            identity: identity
        )
        let row = DuplicateFileRow(
            duplicates: DuplicateLibrary(defaults: defaults.defaults), preview: QuickLookTarget(), file: copy,
            group: DuplicateGroup(id: "org.example", files: [copy, other]), isSelected: false, canChangeSelection: true
        )
        try Self.expectTheEndOnTheMiddle(of: row, width: 560, ends: 3)
    }

    @Test func aCommandStandsUnderItsSentenceWithCopyOnItsLine() throws {
        let command = CommandToRun(
            app: "Example", said: Text(verbatim: "Example keeps a helper running."), command: "example --uninstall",
            isForAfterwards: false
        )
        let pixels = try Rendered(inAWindowOf: CommandToRunRow(command: command), width: 320)
        let scale = pixels.scale
        let words = Int(20 * scale)..<Int(240 * scale)
        let end = Int(270 * scale)..<pixels.columns
        let inked = (0..<pixels.lines).filter { y in words.contains { pixels.gray($0, y) < 200 } }
        let lines = inked.reduce(into: [[Int]]()) { lines, y in
            if lines.last?.last == y - 1 { lines[lines.count - 1].append(y) } else { lines.append([y]) }
        }
        let isDark = { (line: [Int]) in line.contains { y in words.contains { pixels.gray($0, y) < 60 } } }
        try #require(lines.count == 2, "\(lines.count) lines of words")
        #expect(!isDark(lines[0]), "the sentence is in the secondary color")
        #expect(isDark(lines[1]), "the command is under the sentence, in the color of text")
        let copy = (0..<pixels.lines).filter { y in end.contains { pixels.gray($0, y) < 200 } }
        let copyMiddle = Double(try #require(copy.first) + (try #require(copy.last))) / 2 / scale
        let commandMiddle = Double(lines[1][0] + lines[1][lines[1].count - 1]) / 2 / scale
        #expect(abs(copyMiddle - commandMiddle) <= Self.tolerance, "Copy \(copyMiddle), command \(commandMiddle)")
    }

    @Test func theSentenceOfLinesToCopyTakesTheWholeWidthAndCopySitsOnTheLines() async throws {
        let sentence = Text(verbatim: "Run these in Terminal. Each one deletes what it names, without the Trash.")
        let width = try await OwnSize.of(sentence.font(.caption)).width + 20
        let copyable = CopyableLines(caption: sentence, lines: ["example cache prune", "example cache clean"])
        let pixels = try Rendered(inAWindowOf: copyable, width: width)
        let scale = pixels.scale
        let words = Int(20 * scale)..<Int((width - 60) * scale)
        let end = Int((width - 30) * scale)..<Int((width + 20) * scale)
        let inked = (0..<pixels.lines).filter { y in words.contains { pixels.gray($0, y) < 200 } }
        let lines = inked.reduce(into: [[Int]]()) { lines, y in
            if lines.last?.last == y - 1 { lines[lines.count - 1].append(y) } else { lines.append([y]) }
        }
        let isDark = { (line: [Int]) in line.contains { y in words.contains { pixels.gray($0, y) < 60 } } }
        let sentenceLines = lines.filter { !isDark($0) }
        let commands = lines.filter(isDark).flatMap(\.self)
        #expect(sentenceLines.count == 1, "the sentence takes \(sentenceLines.count) lines in \(width) points")
        let copy = (0..<pixels.lines).filter { y in end.contains { pixels.gray($0, y) < 60 } }
        let copyMiddle = Double(try #require(copy.first) + (try #require(copy.last))) / 2 / scale
        let commandsMiddle = Double(try #require(commands.first) + (try #require(commands.last))) / 2 / scale
        #expect(abs(copyMiddle - commandsMiddle) <= Self.tolerance, "Copy \(copyMiddle), commands \(commandsMiddle)")
    }

    @Test func theButtonsBesideFilesSelectedOutsideASearchSitOnTheMiddleOfItsWords() throws {
        let line = OutsideTheSearchLine(count: 3, isKept: false, keep: {}, deselect: {})
        try Self.expectTheEndOnTheMiddle(of: line, width: 330, ends: 2)
    }

    @Test func theCheckboxAndTheSymbolOfARemovalRowSitOnTheMiddleOfItsLines() async throws {
        let row = RemovalRow(
            url: URL(filePath: "/org.example/Thing"), folder: "Inside a folder listed above", icon: .symbol("folder"),
            detail: "Why it is listed.", kind: "Application Support", size: 4_000, selection: Rows(), isSelected: false
        )
        try Self.expectTheStartOnTheMiddle(of: row, width: 720)
        try await Self.expectTheCheckboxOnTheMiddle(of: row, width: 720)
    }

    @Test func theSymbolInPlaceOfTheCheckboxOfARowThatStaysSitsOnTheMiddleOfItsLines() throws {
        let row = RemovalRow(
            url: URL(filePath: "/org.example/Thing"), folder: "Inside a folder listed above", icon: .symbol("folder"),
            detail: "Why it is listed.", kind: "Application Support", size: 4_000, isLocked: true, selection: Rows(),
            isSelected: false
        )
        try Self.expectTheStartOnTheMiddle(of: row, width: 720)
    }

    @Test func theCheckboxOfAHistoryRecordAndTheSymbolInItsPlaceSitOnTheMiddleOfItsLines() async throws {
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
            batch: UUID(), item: item, size: 303_000, source: "Example", tool: Tool.developer.rawValue,
            sharedStorage: true
        )
        let inTrash = HistoryRecordRow(
            history: history, record: record, place: .inTrash, failure: nil, isSelected: false
        )
        let gone = HistoryRecordRow(history: history, record: record, place: .gone, failure: nil, isSelected: false)
        try await Self.expectTheCheckboxOnTheMiddle(of: inTrash, width: 520)
        try Self.expectTheStartOnTheMiddle(of: gone, width: 520)
    }

    @Test func theSymbolOfARefusalSitsOnTheMiddleOfItsLines() throws {
        let failure = TrashFailure(url: URL(filePath: "/org.example/Thing"), reason: .locked)
        let record = RefusalRecord(failure: failure, source: "Example", tool: Tool.developer.rawValue)
        let row = RefusalRecordRow(record: record, isExcluded: false, isStillThere: true)
        try Self.expectTheStartOnTheMiddle(of: row, width: 300)
    }

    @Test func theSymbolOfADeviceBackupSitsOnTheMiddleOfItsLines() throws {
        let item = InstallerItem(
            url: URL(filePath: "/org.example/Backup"), kind: .deviceBackup, name: "Example iPhone",
            size: 5_000_000_000, date: .now, installedApp: nil, isReadOnly: true, notes: [.encrypted]
        )
        try Self.expectTheStartOnTheMiddle(of: BackupRow(item: item, isFirst: true), width: 520)
    }

    @Test func theCheckboxAndTheThumbnailOfACopySitOnTheMiddleOfItsLines() async throws {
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
            group: DuplicateGroup(id: "org.example", files: [copy, other]), isSelected: false, canChangeSelection: true
        )
        try Self.expectTheStartOnTheMiddle(of: row, width: 560)
        try await Self.expectTheCheckboxOnTheMiddle(of: row, width: 560)
    }

    @Test func theMarkOfACopyThatStaysSitsOnTheMiddleOfItsLines() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "Copy.txt")
        try Data("copy".utf8).write(to: url)
        let identity = try #require(FileIdentity.of(url))
        let defaults = try MadeUpDefaults()
        defer { defaults.forget() }
        let copy = DuplicateFile(
            url: url, size: 210_000, reclaimableSize: 210_000, allocatedSize: 212_992, identity: identity,
            heldBack: .inTheCloud
        )
        let other = DuplicateFile(
            url: folder.appending(path: "Other.txt"), size: 210_000, reclaimableSize: 210_000, allocatedSize: 212_992,
            identity: identity
        )
        let row = DuplicateFileRow(
            duplicates: DuplicateLibrary(defaults: defaults.defaults), preview: QuickLookTarget(), file: copy,
            group: DuplicateGroup(id: "org.example", files: [copy, other]), isSelected: false, canChangeSelection: true
        )
        try Self.expectTheStartOnTheMiddle(of: row, width: 560)
    }

    @Test func theStateOfABackgroundItemSitsOnTheMiddleOfItsLines() throws {
        let item = BackgroundItem(
            label: "org.example.agent", kind: .agent, source: .userLibrary,
            plistURL: URL(filePath: "/org.example/org.example.agent.plist"), program: "/org.example/agent",
            runsAtLoad: true, keepsAlive: false, ownerBundleIdentifier: nil, ownerName: nil, ownerURL: nil,
            isOrphan: false, state: .loaded, isDisabled: false
        )
        try Self.expectTheStartOnTheMiddle(of: BackgroundItemRow(item: item, ownerName: "Example"), width: 300)
    }

    private static let tolerance = 2.0

    /// What stands before the words, a symbol or a mark, sits on the middle of the lines the words take.
    private static func expectTheStartOnTheMiddle(of row: some View, width: CGFloat) throws {
        let runs = Ink.runs(of: row, width: width)
        let words = try #require(words(in: runs), "\(runs)")
        try #require(words.height > 18, "the words take one line: \(runs)")
        let starts = runs.filter { $0.maxX <= words.minX }
        try #require(!starts.isEmpty, "\(runs)")
        for start in starts {
            #expect(abs(start.midY - words.midY) <= tolerance, "words \(words), start \(start)")
        }
    }

    /// `ImageRenderer` draws AppKit's checkbox only as a placeholder, so the row is laid out in a window.
    private static func expectTheCheckboxOnTheMiddle(of row: some View, width: CGFloat) async throws {
        let placed = Placed()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: 200), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        let host = NSHostingView(
            rootView: row
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("host")) } action: { placed.row = $0 }
                .frame(width: width, height: 200, alignment: .top)
                .coordinateSpace(.named("host"))
        )
        window.contentView = host
        try await until("the row is laid out", pause: .milliseconds(5)) {
            window.layoutIfNeeded()
            return placed.row != .zero
        }
        let checkbox = try #require(checkbox(in: host))
        let box = checkbox.convert(checkbox.bounds, to: host)
        try #require(placed.row.height > 30, "the row takes one line: \(placed.row)")
        #expect(abs(box.midY - placed.row.midY) <= 1, "row \(placed.row), checkbox \(box)")
    }

    private final class Placed {
        var row = CGRect.zero
    }

    private static func checkbox(in view: NSView) -> NSView? {
        for subview in view.subviews {
            if subview is RowCheckboxButton { return subview }
            if let found = checkbox(in: subview) { return found }
        }
        return nil
    }

    private static func expectTheEndOnTheMiddle(of row: some View, width: CGFloat, ends count: Int) throws {
        let runs = Ink.runs(of: row, width: width)
        let words = try #require(words(in: runs), "\(runs)")
        try #require(words.height > 18, "the words take one line: \(runs)")
        let ends = runs.filter { $0.minX >= words.maxX }
        try #require(ends.count == count, "\(runs)")
        for end in ends {
            #expect(abs(end.midY - words.midY) <= tolerance, "words \(words), end \(end)")
        }
    }

    private static func words(in runs: [CGRect]) -> CGRect? {
        runs.max { $0.height < $1.height }
    }
}
