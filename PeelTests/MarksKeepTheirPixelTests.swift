import AppKit
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

/// Each mark beside words drawn sixteen times, a sixteenth of a pixel lower each time: it keeps its place beside the
/// words only while as many pixels stay between them wherever they fall.
@MainActor
struct MarksKeepTheirPixelTests {
    enum Capsule: CaseIterable, Sendable {
        case state, badge, count
    }

    enum RowWithASymbol: CaseIterable, Sendable {
        case history, backup, refusal, removal, removalOnTwoLines
    }

    enum JobState: CaseIterable, Sendable {
        case running, loaded, notLoaded, disabled, unknown

        var state: BackgroundItem.State {
            switch self {
            case .running: .running(pid: 42)
            case .loaded, .disabled: .loaded
            case .notLoaded: .notLoaded
            case .unknown: .unknown
            }
        }
    }

    private final class Rows: RowSelection {
        var selectedURLs: Set<URL> = []
    }

    private enum Mark {
        case grayAfterTheWords
        case capsuleAfterTheWords
        case colored
        case coloredBeforeTheWords
        case beforeTheWords
        case lastAfterTheWords
    }

    @Test(arguments: [Font.caption, .subheadline.weight(.semibold), .body, .title.bold()])
    func aNotesCircleKeepsItsPixelBesideItsWords(font: Font) throws {
        let gaps = try Self.gaps(of: .grayAfterTheWords) { offset in
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: "Hxe").font(font)
                InfoNote(name: "Hxe", detail: nil).beside(font)
            }
            .padding(.top, offset)
        }

        #expect(Set(gaps).count == 1, "the circle's top \(gaps) pixels above the baseline")
    }

    @Test func aNoticesCircleAndSymbolKeepTheirPixelsBesideItsTitle() throws {
        let notice = { (offset: CGFloat) in
            Notice(title: Text(verbatim: "Hxe notice"), detail: Text(verbatim: "More."), kind: .caution) {
                EmptyView()
            }
            .padding(.top, offset)
        }
        let circle = try Self.gaps(of: .grayAfterTheWords, notice)
        let symbol = try Self.gaps(of: .colored, notice)

        #expect(Set(circle).count == 1, "the circle's top \(circle) pixels above the baseline")
        #expect(Set(symbol).count == 1, "the symbol's top \(symbol) pixels above the baseline")
    }

    @Test(arguments: Capsule.allCases)
    func aCapsuleKeepsItsPixelBesideItsWords(capsule: Capsule) throws {
        let gaps = try Self.gaps(of: .capsuleAfterTheWords) { offset in
            Group {
                switch capsule {
                case .state:
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(verbatim: "Hxe")
                        StatePill(title: "On", symbol: "checkmark.circle.fill", tint: .green)
                    }
                    .font(.body)
                case .badge:
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(verbatim: "Hxe")
                        Badge(title: Text(verbatim: "Shared"), systemImage: "person.2").besideWords(in: .callout)
                    }
                    .font(.callout)
                case .count:
                    TitleWithCount(count: 3, systemImage: "doc") { Text(verbatim: "Hxe").pageTitle() }
                }
            }
            .padding(.top, offset)
        }

        #expect(Set(gaps).count == 1, "the capsule's top \(gaps) pixels above the baseline")
    }

    @Test func theBadgesUnderAnAppsNameKeepTheirPixelBesideItsIdentifier() throws {
        let gaps = try Self.gaps(of: .capsuleAfterTheWords) { offset in
            FlowLayout(spacing: 6) {
                Text(verbatim: "Hxe")
                    .font(.subheadline.monospaced())
                    .middleOfCapitals(in: .subheadline.monospaced())
                Badge(title: Text(verbatim: "App Store"), systemImage: "bag")
            }
            .padding(.top, offset)
        }

        #expect(Set(gaps).count == 1, "the badge's top \(gaps) pixels above the baseline")
    }

    @Test(arguments: RowWithASymbol.allCases, [CGFloat(2), 1])
    func aRowsSymbolKeepsItsPixelBesideItsLines(row: RowWithASymbol, scale: CGFloat) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let view = Self.view(of: row, keepingHistoryIn: folder)
        let gaps = try Self.gaps(of: .beforeTheWords, width: 520, scale: scale) { view.padding(.top, $0) }

        #expect(Set(gaps).count == 1, "the symbol's top \(gaps) pixels above the first baseline")
    }

    @Test(arguments: JobState.allCases, [CGFloat(2), 1])
    func aBackgroundItemsStateKeepsItsPixelBesideItsLines(state: JobState, scale: CGFloat) throws {
        let item = BackgroundItem(
            label: "org.example.agent", kind: .agent, source: .userLibrary,
            plistURL: URL(filePath: "/org.example/org.example.agent.plist"), program: "/org.example/agent",
            runsAtLoad: true, keepsAlive: false, ownerBundleIdentifier: nil, ownerName: nil, ownerURL: nil,
            isOrphan: false, state: state.state, isDisabled: state == .disabled
        )
        let gaps = try Self.gaps(of: .beforeTheWords, width: 300, scale: scale) { offset in
            BackgroundItemRow(item: item, ownerName: "Example").padding(.top, offset)
        }

        #expect(Set(gaps).count == 1, "the state's top \(gaps) pixels above the first baseline")
    }

    @Test(arguments: [CGFloat(2), 1])
    func aCopysThumbnailAndMarkKeepTheirPixelsBesideItsLines(scale: CGFloat) throws {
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
        let row = { (offset: CGFloat) in
            DuplicateFileRow(
                duplicates: DuplicateLibrary(defaults: defaults.defaults), preview: QuickLookTarget(), file: copy,
                group: DuplicateGroup(id: "org.example", files: [copy, other]), isSelected: false,
                canChangeSelection: true
            )
            .padding(.top, offset)
        }
        let thumbnail = try Self.gaps(of: .beforeTheWords, width: 560, scale: scale, row)
        let mark = try Self.gaps(of: .coloredBeforeTheWords, width: 560, scale: scale, row)

        #expect(Set(thumbnail).count == 1, "the thumbnail's top \(thumbnail) pixels above the first baseline")
        #expect(Set(mark).count == 1, "the mark's top \(mark) pixels above the first baseline")
    }

    @Test(arguments: [false, true], [CGFloat(2), 1])
    func aRemovalRowsNoteKeepsItsPixelBesideItsSize(onTwoLines: Bool, scale: CGFloat) throws {
        let gaps = try Self.gaps(of: .lastAfterTheWords, width: 720, scale: scale) { offset in
            Self.removalRow(symbol: "folder", onTwoLines: onTwoLines).padding(.top, offset)
        }

        #expect(Set(gaps).count == 1, "the note's top \(gaps) pixels above the first baseline")
    }

    @available(macOS 27, *)
    @Test(arguments: [CGFloat(2), 1])
    func aNarrowRemovalRowsSymbolAndNoteKeepTheirPixels(scale: CGFloat) throws {
        let row = { (offset: CGFloat) in
            Self.removalRow(symbol: "shippingbox", onTwoLines: false).padding(.top, offset)
        }
        let width = RemovalRow.compactBelow(hasKind: false) - 20
        let symbol = try Self.gaps(of: .beforeTheWords, width: width, scale: scale, row)
        let note = try Self.gaps(of: .lastAfterTheWords, width: width, scale: scale, row)

        #expect(Set(symbol).count == 1, "the symbol's top \(symbol) pixels above the first baseline")
        #expect(Set(note).count == 1, "the note's top \(note) pixels above the first baseline")
    }

    private static func removalRow(symbol: String, onTwoLines: Bool) -> RemovalRow {
        RemovalRow(
            url: URL(filePath: "/org.example/Something.app/Contents"), folder: onTwoLines ? "Folder" : nil,
            icon: .symbol(symbol), detail: "Why it is listed.", size: 4_000, selection: Rows(), isSelected: false
        )
    }

    private static func view(of row: RowWithASymbol, keepingHistoryIn folder: URL) -> AnyView {
        switch row {
        case .history:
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
            return AnyView(
                HistoryRecordRow(history: history, record: record, place: .inTrash, failure: nil, isSelected: false)
            )
        case .backup:
            let item = InstallerItem(
                url: URL(filePath: "/org.example/Backup"), kind: .deviceBackup, name: "Example iPhone",
                size: 5_000_000_000, date: .now, installedApp: nil, isReadOnly: true, notes: [.encrypted]
            )
            return AnyView(BackupRow(item: item, isFirst: true))
        case .refusal:
            let failure = TrashFailure(url: URL(filePath: "/org.example/Thing"), reason: .locked)
            let record = RefusalRecord(failure: failure, source: "Example", tool: Tool.developer.rawValue)
            return AnyView(RefusalRecordRow(record: record, isExcluded: false, isStillThere: false))
        case .removal:
            return AnyView(removalRow(symbol: "shippingbox", onTwoLines: false))
        case .removalOnTwoLines:
            return AnyView(removalRow(symbol: "shippingbox", onTwoLines: true))
        }
    }

    /// For each offset, how many pixels above the words' baseline the top of `mark` is drawn.
    private static func gaps(
        of mark: Mark, width: CGFloat = 420, scale: CGFloat = 2, _ view: (CGFloat) -> some View
    ) throws -> [Int] {
        try (0..<16).map { step in
            let pixels = try Rendered(of: view(CGFloat(step) / (16 * scale)), width: width, scale: scale)
            let words = (0..<pixels.columns).filter { x in
                (0..<pixels.lines).contains { !pixels.isColored(x, $0) && pixels.gray(x, $0) < 60 }
            }
            let start = try #require(words.first), end = try #require(words.last)
            let baseline = try #require(pixels.baseline(of: words, in: 0..<pixels.lines, isInk: { $0 < 60 }))
            let isMark: (Int, Int) -> Bool
            switch mark {
            case .grayAfterTheWords:
                isMark = { x, y in x > end && !pixels.isColored(x, y) && pixels.gray(x, y) < 200 }
            case .capsuleAfterTheWords:
                isMark = { x, y in x > end && pixels.gray(x, y) < 250 }
            case .colored:
                isMark = { x, y in pixels.isColored(x, y) }
            case .coloredBeforeTheWords:
                isMark = { x, y in x < start && pixels.isColored(x, y) }
            case .beforeTheWords, .lastAfterTheWords:
                // The words' own edges and the gray line under them stand with them, nearer than any mark.
                let marks = markColumns(in: pixels)
                let wordsIndex = try #require(marks.firstIndex { $0.contains(start) })
                let index = mark == .beforeTheWords ? wordsIndex - 1 : marks.count - 1
                try #require(index >= 0 && index != wordsIndex, "no mark \(mark) in \(marks)")
                isMark = { x, y in marks[index].contains(x) && pixels.gray(x, y) < 200 }
            }
            let top = try #require((0..<pixels.lines).first { y in (0..<pixels.columns).contains { isMark($0, y) } })
            return Int((baseline * pixels.scale).rounded()) - top
        }
    }

    /// The columns of each mark, apart wherever three points or more take nothing: further than the dashes of a dashed
    /// circle stand apart, and nearer than a row's symbol stands to its words.
    private static func markColumns(in pixels: Rendered) -> [ClosedRange<Int>] {
        let inked = (0..<pixels.columns).filter { x in (0..<pixels.lines).contains { pixels.gray(x, $0) < 200 } }
        var marks: [ClosedRange<Int>] = []
        for x in inked {
            if let last = marks.last, CGFloat(x - last.upperBound - 1) < 3 * pixels.scale {
                marks[marks.count - 1] = last.lowerBound...x
            } else {
                marks.append(x...x)
            }
        }
        return marks
    }
}
