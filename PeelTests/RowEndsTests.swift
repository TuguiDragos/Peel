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
        let runs = Self.inkRuns(of: row, width: 300)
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
            batch: UUID(), item: item, size: 303_000, source: "Example", tool: Tool.developer.rawValue
        )
        let row = HistoryRecordRow(history: history, record: record, place: .inTrash, failure: nil, isSelected: false)
        try Self.expectTheEndOnTheMiddle(of: row, width: 520, ends: 1)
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

    @Test func theCopyButtonOfACommandSitsOnTheMiddleOfItsSentence() throws {
        let command = CommandToRun(
            app: "Example",
            said: Text(verbatim: "Example leaves a service that runs until this command removes it, before the app goes."),
            command: "example --uninstall", isForAfterwards: false
        )
        try Self.expectTheEndOnTheMiddle(of: CommandToRunRow(command: command), width: 320, ends: 2)
    }

    @Test func theButtonsBesideFilesSelectedOutsideASearchSitOnTheMiddleOfItsWords() throws {
        let line = OutsideTheSearchLine(count: 3, isKept: false, keep: {}, deselect: {})
        try Self.expectTheEndOnTheMiddle(of: line, width: 330, ends: 2)
    }

    private static let tolerance = 2.0

    private static func expectTheEndOnTheMiddle(of row: some View, width: CGFloat, ends count: Int) throws {
        let runs = inkRuns(of: row, width: width)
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

    private static func inkRuns(of view: some View, width: CGFloat) -> [CGRect] {
        let renderer = ImageRenderer(
            content: view.frame(width: width).padding(.vertical, 6).background(.white)
                .environment(\.colorScheme, .light)
        )
        renderer.scale = 2
        guard let image = renderer.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return [] }
        let columns = image.width, lines = image.height
        var bytes = [UInt8](repeating: 255, count: columns * lines * 4)
        guard let context = CGContext(
            data: &bytes, width: columns, height: lines, bitsPerComponent: 8, bytesPerRow: columns * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: lines))
        func isInk(_ x: Int, _ y: Int) -> Bool {
            let index = (y * columns + x) * 4
            return min(bytes[index], bytes[index + 1], bytes[index + 2]) < 200
        }
        let inked = (0..<columns).map { x in (0..<lines).contains { isInk(x, $0) } }
        var runs: [CGRect] = []
        var x = 0
        while x < columns {
            guard inked[x] else {
                x += 1
                continue
            }
            var end = x
            var probe = x + 1
            while probe < columns, probe - end <= 12 {
                if inked[probe] { end = probe }
                probe += 1
            }
            let rows = (0..<lines).filter { y in (x...end).contains { isInk($0, y) } }
            if let top = rows.first, let bottom = rows.last {
                runs.append(CGRect(
                    x: Double(x) / 2, y: Double(top) / 2, width: Double(end - x + 1) / 2,
                    height: Double(bottom - top + 1) / 2
                ))
            }
            x = end + 1
        }
        return runs
    }
}
