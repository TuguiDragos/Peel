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

    enum RowWithAnEnd: CaseIterable, Sendable {
        case copyThatStays, copy, refusal, savedSettings, savedSettingsUnreadable, placeOnOneLine, placeOnTwoLines
        case folderInAList, app, backup, historyRecord, removal
        case commandToRun, copyableLines, switchWithACaption, tweakWithACaption, askZsh, homebrewFindingCommand

        nonisolated static let symbolsBeforeTheWords: [Self] = [.placeOnOneLine, .placeOnTwoLines]
    }

    enum RowWithACheckbox: CaseIterable, Sendable {
        case removal, copy, historyRecord, cloudFolder, timeMachine
    }

    /// Columns in points from the row's leading edge, or from its trailing edge when negative.
    struct Columns: Sendable {
        let from: CGFloat
        let to: CGFloat

        init(_ from: CGFloat, _ to: CGFloat) {
            (self.from, self.to) = (from, to)
        }

        func range(width: CGFloat, scale: CGFloat) -> Range<Int> {
            let from = from < 0 ? width + from : from
            let to = to <= 0 ? width + to : to
            return Int(((20 + from) * scale).rounded())..<Int(((20 + to) * scale).rounded())
        }
    }

    private enum Paint {
        case symbol
        case any

        func takes(_ pixels: Rendered, _ x: Int, _ y: Int) -> Bool {
            switch self {
            case .symbol: pixels.isColored(x, y) || pixels.gray(x, y) < 190
            case .any: pixels.isColored(x, y) || pixels.gray(x, y) < 250
            }
        }
    }

    private struct Ends {
        let view: AnyView
        let width: CGFloat
        let words: Columns
        /// Where the marks begin, in points from the row's leading edge.
        let after: CGFloat
        var inAWindow = false
        /// How dark the words are drawn: secondary words are lighter than the primary ones.
        var wordsInk = 60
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

    @Test(arguments: [CGFloat(2), 1])
    func aBadgeBesideAPathLeavesTheRowsMarksWhereTheyStandWithoutIt(scale: CGFloat) throws {
        let row = { (isLocked: Bool, offset: CGFloat) in
            RemovalRow(
                url: URL(filePath: "/org.example/Hxe.app"), icon: .symbol("app"), detail: "Why it is listed.",
                kind: "App", size: 4_000, isLocked: isLocked, isFirst: true, selection: Rows(), isSelected: false
            )
            .padding(.top, offset)
        }
        // The badged row has the symbol of why in place of its checkbox, which RowEndsTests holds on its lines.
        let marks = ["symbol": Columns(21, 41), "size": Columns(-90, -30), "note": Columns(-20, 0)]
        for (mark, columns) in marks {
            let plain = try Self.gaps(
                ofInkIn: columns, .any, beside: Columns(55, 140), width: 720, scale: scale, inAWindow: true
            ) { row(false, $0) }
            let badged = try Self.gaps(
                ofInkIn: columns, .any, beside: Columns(55, 140), width: 720, scale: scale, inAWindow: true
            ) { row(true, $0) }

            #expect(badged == plain, "the \(mark)'s top \(badged) pixels above the baseline, \(plain) without the badge")
        }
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

    @Test(arguments: ["trash", "globe", "puzzlepiece.extension"], [CGFloat(2), 1])
    func aToolRowsSymbolKeepsItsPixelInItsCircle(symbol: String, scale: CGFloat) throws {
        let row = { (offset: CGFloat) in
            ToolRow(systemImage: symbol) {
                Text(verbatim: "Hxe title")
            } details: {
                EmptyView()
            } trailing: {
                Text(verbatim: "4 KB").rowFigure()
            }
            .padding(.top, offset)
        }
        let circle = try Self.gaps(
            ofInkIn: Columns(12, 16), .any, beside: Columns(40, 200), width: 360, scale: scale, row
        )
        let inside = try Self.gaps(
            ofInkIn: Columns(0, 28), .symbol, beside: Columns(40, 200), width: 360, scale: scale, row
        )

        #expect(Set(circle).count == 1, "the circle's top \(circle) pixels above the baseline")
        #expect(Set(inside).count == 1, "the symbol's top \(inside) pixels above the baseline")
    }

    @Test(arguments: [CGFloat(2), 1])
    func aToolRowsCircleAndFigureKeepTheirPixelsBesideDetailsOnTwoLines(scale: CGFloat) throws {
        let row = { (offset: CGFloat) in
            ToolRow(systemImage: "folder") {
                Text(verbatim: "Hxe title")
            } details: {
                Text(verbatim: "A detail\nsecond detail")
            } trailing: {
                Text(verbatim: "4 KB").rowFigure()
            }
            .padding(.top, offset)
        }
        let circle = try Self.gaps(
            ofInkIn: Columns(12, 16), .any, beside: Columns(40, 200), width: 360, scale: scale, row
        )
        let figure = try Self.gaps(
            ofInkIn: Columns(-40, 0), .symbol, beside: Columns(40, 200), width: 360, scale: scale, row
        )

        #expect(Set(circle).count == 1, "the circle's top \(circle) pixels above the baseline")
        #expect(Set(figure).count == 1, "the figure's top \(figure) pixels above the baseline")
    }

    @Test(arguments: [CGFloat(2), 1])
    func theMarkOnARowsSymbolKeepsItsPixelInItsCircle(scale: CGFloat) throws {
        let row = { (offset: CGFloat) in
            ToolRow(systemImage: "folder") {
                Text(verbatim: "Hxe title")
            } details: {
                Text(verbatim: "A detail line")
            } iconMark: {
                LeftTheTrashMark(kind: .all)
            }
            .padding(.top, offset)
        }
        // Lower than the row's own symbol, the mark's symbol ends lowest in these columns.
        let mark = try Self.gaps(
            ofInkIn: Columns(19, 31), .symbol, fromItsBottom: true, beside: Columns(40, 200), width: 360, scale: scale,
            row
        )

        #expect(Set(mark).count == 1, "the mark's symbol ends \(mark) pixels above the baseline")
    }

    @Test(arguments: RowWithAnEnd.allCases, [CGFloat(2), 1])
    func whatEndsARowKeepsItsPixelBesideItsWords(row: RowWithAnEnd, scale: CGFloat) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let ends = try Self.ends(of: row, keepingFilesIn: folder, defaults: made.defaults)
        try Self.expectMarksAfterTheWordsKeepTheirPixel(ends, scale: scale)
    }

    @available(macOS 27, *)
    @Test(arguments: [CGFloat(2), 1])
    func anAppleIntelligenceRowsButtonKeepsItsPixelBesideItsWords(scale: CGFloat) throws {
        let ends = Ends(
            view: AnyView(AppleIntelligenceRow(feature: .siri)), width: 560, words: Columns(0, 60), after: 400,
            inAWindow: true
        )
        try Self.expectMarksAfterTheWordsKeepTheirPixel(ends, scale: scale)
    }

    private static func expectMarksAfterTheWordsKeepTheirPixel(_ ends: Ends, scale: CGFloat) throws {
        let gaps = try gapsOfEachMark(
            after: ends.after, beside: ends.words, ink: ends.wordsInk, width: ends.width, scale: scale,
            inAWindow: ends.inAWindow
        ) { ends.view.padding(.top, $0) }
        try #require(Set(gaps.map(\.count)).count == 1, "the marks after the words \(gaps)")

        for mark in 0..<(gaps.first?.count ?? 0) {
            let tops = gaps.map { $0[mark] }
            #expect(Set(tops).count == 1, "mark \(mark) after the words, its top \(tops) pixels above the baseline")
        }
    }

    @Test(arguments: RowWithAnEnd.symbolsBeforeTheWords, [CGFloat(2), 1])
    func theSymbolBeforeARowsWordsKeepsItsPixel(row: RowWithAnEnd, scale: CGFloat) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let ends = try Self.ends(of: row, keepingFilesIn: folder, defaults: made.defaults)
        let gaps = try Self.gaps(
            ofInkIn: Columns(0, ends.words.from - 4), .symbol, beside: ends.words, width: ends.width, scale: scale
        ) { ends.view.padding(.top, $0) }

        #expect(Set(gaps).count == 1, "the symbol's top \(gaps) pixels above the baseline")
    }

    @Test(arguments: RowWithACheckbox.allCases, [CGFloat(2), 1])
    func aCheckboxKeepsItsPixelBesideItsWords(row: RowWithACheckbox, scale: CGFloat) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let (view, width, words) = try Self.checkboxRow(row, keepingFilesIn: folder, defaults: made.defaults)
        let gaps = try Self.gaps(
            ofInkIn: Columns(0, 16), .any, beside: words, width: width, scale: scale, inAWindow: true
        ) { view.padding(.top, $0) }

        #expect(Set(gaps).count == 1, "the checkbox's top \(gaps) pixels above the baseline")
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
            return AnyView(historyRecordRow(keepingHistoryIn: folder))
        case .backup:
            return AnyView(backupRow)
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

    private static func ends(of row: RowWithAnEnd, keepingFilesIn folder: URL, defaults: UserDefaults) throws -> Ends {
        switch row {
        case .copyThatStays, .copy:
            let (file, other) = try copies(in: folder, staying: row == .copyThatStays)
            let view = DuplicateFileRow(
                duplicates: DuplicateLibrary(defaults: defaults), preview: QuickLookTarget(), file: file,
                group: DuplicateGroup(id: "org.example", files: [file, other]), isSelected: false,
                canChangeSelection: true, isFirst: true
            )
            return Ends(view: AnyView(view), width: 560, words: Columns(53, 300), after: 300)
        case .refusal:
            let failure = TrashFailure(url: URL(filePath: "/org.example/Thing"), reason: .locked)
            let record = RefusalRecord(failure: failure, source: "Example", tool: Tool.developer.rawValue)
            let view = RefusalRecordRow(record: record, isExcluded: false, isStillThere: true, isFirst: true)
            return Ends(view: AnyView(view), width: 420, words: Columns(30, 150), after: 150)
        case .savedSettings:
            let view = SavedSettingsSection.row(name: "Hxe", date: Date(timeIntervalSince1970: 0)) {
                ShowInFinderButton(url: URL(filePath: "/org.example"))
                RowSymbolButton("Move to Trash", systemImage: "trash") {}
                Button("Put Back") {}
            }
            return Ends(view: AnyView(view), width: 420, words: Columns(0, 30), after: 160, inAWindow: true)
        case .savedSettingsUnreadable:
            let view = SavedSettingsSection.unreadableRow(why: nil)
            return Ends(view: AnyView(view), width: 420, words: Columns(22, 80), after: 80)
        case .placeOnOneLine, .placeOnTwoLines:
            let url = URL(filePath: "/org.example/Caches")
            let view = SpaceDetailView.place(url, size: SizeTotal(known: 4_000, isComplete: true)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: url.abbreviatedPath)
                    if row == .placeOnTwoLines {
                        Text(verbatim: "Kept by Hxe").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            return Ends(view: AnyView(view), width: 420, words: Columns(30, 100), after: 160)
        case .folderInAList:
            let view = FolderListPopover.row(of: URL(filePath: "/org.example/Folder"), size: 4_000)
            return Ends(view: AnyView(view), width: 372, words: Columns(0, 100), after: 160)
        case .app:
            let library = AppLibrary(
                defaults: defaults, releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "notes.json")),
                appMemory: AppMemory(url: folder.appending(path: "apps.json"))
            )
            let app = InstalledApp(
                url: URL(filePath: "/org.example/Hxe.app", directoryHint: .isDirectory),
                bundleIdentifier: "org.example.hxe", name: "Hxe"
            )
            let view = AppRow(
                library: library, app: app, updateStatus: nil, size: 4_000, isUnmeasured: false, sharesStorage: true,
                teamChange: TeamRegistry.Change(
                    bundleIdentifier: "org.example.hxe", previous: "AAAAAAAAAA", current: "BBBBBBBBBB"
                ),
                sort: .name, hasUpdate: false, isPicked: false, canBePicked: true, isExcluded: true
            )
            return Ends(view: AnyView(view), width: 520, words: Columns(70, 100), after: 200)
        case .backup:
            return Ends(view: AnyView(backupRow), width: 520, words: Columns(30, 150), after: 300)
        case .historyRecord:
            let view = historyRecordRow(keepingHistoryIn: folder, isFirst: true)
            return Ends(view: AnyView(view), width: 520, words: Columns(53, 150), after: 300)
        case .removal:
            let view = RemovalRow(
                url: URL(filePath: "/org.example/Something.app/Contents"), icon: .symbol("shippingbox"),
                detail: "Why it is listed.", size: 4_000, isFirst: true, selection: Rows(), isSelected: false
            )
            return Ends(view: AnyView(view), width: 720, words: Columns(53, 150), after: 400)
        case .commandToRun:
            // The command is the only words in the color of text: its sentence above it is secondary.
            let command = CommandToRun(
                app: "Hxe", said: Text(verbatim: "Hxe keeps a helper running after it goes."),
                command: "hxe --uninstall", isForAfterwards: false
            )
            return Ends(
                view: AnyView(CommandToRunRow(command: command)), width: 420, words: Columns(0, 200), after: 300,
                inAWindow: true
            )
        case .copyableLines:
            // Copy keeps its pixel beside the line it copies, whose words alone stand in the columns measured.
            let view = CopyableLines(caption: Text(verbatim: "Add it"), lines: ["hxe --add-the-line-to-zshrc"])
            return Ends(view: AnyView(view), width: 480, words: Columns(80, 160), after: 300, inAWindow: true)
        case .switchWithACaption:
            let view = TerminalSwitchRow(
                title: "Hxe setting", detail: "Detail.", footnote: nil,
                caption: "Set in a file your Git settings include", isOn: .constant(true), isDisabled: false
            )
            return Ends(view: AnyView(view), width: 480, words: Columns(0, 80), after: 300, inAWindow: true)
        case .tweakWithACaption:
            let tweak = try #require(TweakCatalog.all.first { tweak in
                guard case .aSwitch = tweak.kind else { return false }
                return tweak.restart == .dock && tweak.onlyWhile == nil
            })
            let library = TweakLibrary(store: FakeTweakStore(), defaults: defaults, restart: { _ in })
            let view = TweakRow(tweak: tweak).environment(library)
            return Ends(view: AnyView(view), width: 560, words: Columns(0, 60), after: 440, inAWindow: true)
        case .askZsh:
            let state = ShellLibrary.State(
                startupFile: folder.appending(path: ".zshrc"), isZshsAnswer: true, isSourced: true,
                setsItsOwnPrompt: false
            )
            let view = ShellLineRow(state: state).environment(ShellLibrary(folder: folder, home: folder))
            return Ends(view: AnyView(view), width: 520, words: Columns(30, 150), after: 400, inAWindow: true)
        case .homebrewFindingCommand:
            let finding = HomebrewFinding(text: "Hxe", remedy: nil, commands: ["brew doctor"])
            return Ends(
                view: AnyView(HomebrewFindingRow(finding: finding)), width: 480, words: Columns(65, 105), after: 122,
                inAWindow: true
            )
        }
    }

    private static func historyRecordRow(keepingHistoryIn folder: URL, isFirst: Bool = false) -> HistoryRecordRow {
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
        return HistoryRecordRow(
            history: history, record: record, place: .inTrash, failure: nil, isSelected: false, isFirst: isFirst
        )
    }

    private static var backupRow: BackupRow {
        let item = InstallerItem(
            url: URL(filePath: "/org.example/Backup"), kind: .deviceBackup, name: "Example iPhone",
            size: 5_000_000_000, date: .now, installedApp: nil, isReadOnly: true, notes: [.encrypted]
        )
        return BackupRow(item: item, isFirst: true)
    }

    private static func checkboxRow(
        _ row: RowWithACheckbox, keepingFilesIn folder: URL, defaults: UserDefaults
    ) throws -> (view: AnyView, width: CGFloat, words: Columns) {
        switch row {
        case .removal:
            let view = RemovalRow(
                url: URL(filePath: "/org.example/Something.app/Contents"), icon: .symbol("shippingbox"),
                detail: "Why it is listed.", size: 4_000, isFirst: true, selection: Rows(), isSelected: false
            )
            return (AnyView(view), 720, Columns(53, 150))
        case .copy:
            let (file, other) = try copies(in: folder, staying: false)
            let view = DuplicateFileRow(
                duplicates: DuplicateLibrary(defaults: defaults), preview: QuickLookTarget(), file: file,
                group: DuplicateGroup(id: "org.example", files: [file, other]), isSelected: false,
                canChangeSelection: true, isFirst: true
            )
            return (AnyView(view), 560, Columns(53, 300))
        case .historyRecord:
            return (AnyView(historyRecordRow(keepingHistoryIn: folder, isFirst: true)), 520, Columns(53, 150))
        case .cloudFolder:
            let view = CloudFolderRow(
                folder: CloudFolder(url: URL(filePath: "/org.example/Hxe"), names: ["Hxe", "Docs"], files: []),
                rows: SelectableRows(rows: [], selectable: [], recommended: []), isOpen: false, isFirst: true,
                selection: Rows(), ask: {}, toggleOpen: {}
            )
            return (AnyView(view), 560, Columns(77, 150))
        case .timeMachine:
            let view = ProjectDetailView.backupsCheckbox(isOn: .constant(false), canMark: true, othersNote: nil)
                .frame(maxWidth: .infinity, alignment: .leading)
            return (AnyView(view), 420, Columns(23, 150))
        }
    }

    private static func copies(in folder: URL, staying: Bool) throws -> (DuplicateFile, DuplicateFile) {
        let url = folder.appending(path: "Copy.txt")
        try Data("copy".utf8).write(to: url)
        let identity = try #require(FileIdentity.of(url))
        let copy = DuplicateFile(
            url: url, size: 210_000, reclaimableSize: 210_000, allocatedSize: 212_992, identity: identity,
            heldBack: staying ? .inTheCloud : nil
        )
        let other = DuplicateFile(
            url: folder.appending(path: "Other.txt"), size: 210_000, reclaimableSize: 210_000, allocatedSize: 212_992,
            identity: identity
        )
        return (copy, other)
    }

    private static func rendered(
        _ view: some View, width: CGFloat, scale: CGFloat, inAWindow: Bool
    ) throws -> Rendered {
        inAWindow
            ? try Rendered(inAWindowOf: view, width: width, scale: scale)
            : try Rendered(of: view, width: width, scale: scale)
    }

    private static func baseline(
        of words: Columns, in pixels: Rendered, width: CGFloat, ink: Int = 60
    ) throws -> Int {
        let columns = Array(words.range(width: width, scale: pixels.scale)).filter { x in
            (0..<pixels.lines).contains { !pixels.isColored(x, $0) && pixels.gray(x, $0) < ink }
        }
        let baseline = try #require(pixels.baseline(of: columns, in: 0..<pixels.lines, isInk: { $0 < ink }), "no words")
        return Int((baseline * pixels.scale).rounded())
    }

    private static func gaps(
        ofInkIn columns: Columns, _ paint: Paint, fromItsBottom: Bool = false, beside words: Columns, width: CGFloat,
        scale: CGFloat, inAWindow: Bool = false, _ view: (CGFloat) -> some View
    ) throws -> [Int] {
        try (0..<16).map { step in
            let pixels = try rendered(
                view(CGFloat(step) / (16 * scale)), width: width, scale: scale, inAWindow: inAWindow
            )
            let range = columns.range(width: width, scale: scale)
            let rows = (0..<pixels.lines).filter { y in range.contains { paint.takes(pixels, $0, y) } }
            let edge = try #require(fromItsBottom ? rows.last.map { $0 + 1 } : rows.first, "nothing drawn there")
            return try baseline(of: words, in: pixels, width: width) - edge
        }
    }

    private static func gapsOfEachMark(
        after: CGFloat, beside words: Columns, ink: Int, width: CGFloat, scale: CGFloat, inAWindow: Bool,
        _ view: (CGFloat) -> some View
    ) throws -> [[Int]] {
        try (0..<16).map { step in
            let pixels = try rendered(
                view(CGFloat(step) / (16 * scale)), width: width, scale: scale, inAWindow: inAWindow
            )
            let baseline = try baseline(of: words, in: pixels, width: width, ink: ink)
            let start = Int(((20 + after) * scale).rounded())
            let inked = (start..<pixels.columns).filter { x in
                (0..<pixels.lines).contains { Paint.any.takes(pixels, x, $0) }
            }
            var marks: [ClosedRange<Int>] = []
            for x in inked {
                if let last = marks.last, CGFloat(x - last.upperBound - 1) < 3 * scale {
                    marks[marks.count - 1] = last.lowerBound...x
                } else {
                    marks.append(x...x)
                }
            }
            return try marks.map { mark in
                let top = try #require(
                    (0..<pixels.lines).first { y in mark.contains { Paint.any.takes(pixels, $0, y) } }
                )
                return baseline - top
            }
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
