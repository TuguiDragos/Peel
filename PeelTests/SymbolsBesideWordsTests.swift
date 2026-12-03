import AppKit
@testable import Peel
import SwiftUI
import Testing

nonisolated private let noticeSymbols: [String?] = [
    nil, "info.circle.fill", "exclamationmark.shield.fill", "link", "lock.shield",
]

@MainActor
struct SymbolsBesideWordsTests {
    enum Row: String, CaseIterable, Sendable {
        case middles, baselines, fontOnTheTitle, checkboxLine, twoLines
    }

    @Test(arguments: Row.allCases, [Font.caption, .callout.weight(.semibold), .body, .title3.weight(.semibold)])
    func theNotesBoxSitsOnTheMiddleOfTheFirstLineBesideIt(row: Row, font: Font) throws {
        let frames = Frames()
        _ = Self.render(Self.row(row, font: font, frames: frames))
        let lineHeight = try #require(Self.lineHeight(of: font))
        let firstLineMiddle = frames.title.minY + lineHeight / 2

        #expect(abs(frames.note.midY - firstLineMiddle) <= 0.25, "box at \(frames.note.midY), line at \(firstLineMiddle)")
    }

    @Test(arguments: Row.allCases, [
        Font.caption, .callout.weight(.semibold), .body, .title3.weight(.semibold), .subheadline.weight(.semibold),
    ])
    func theCircleSitsOnTheMiddleOfTheCapitalsBesideIt(row: Row, font: Font) throws {
        let pixels = try Rendered(of: Self.row(row, font: font, frames: Frames(), words: "Hxe"), scale: 4)
        let (words, circle) = try #require(Self.wordsAndCircle(in: pixels))
        let firstLine = try #require(Self.firstLine(of: words, in: pixels))
        let baseline = try #require(pixels.baseline(of: words, in: firstLine, isInk: Self.isInk))

        let capitals = baseline - Double(font.capHeight) / 2
        let middle = try #require(Self.middle(of: circle, in: pixels))
        #expect(abs(middle - capitals) <= 0.25, "circle at \(middle), capitals at \(capitals)")
    }

    @Test(arguments: Row.allCases)
    func aCircleShorterThanTheCapitalsBesideItSitsOnTheMiddleOfTheLowercaseLetters(row: Row) throws {
        let font = Font.title.bold()
        let pixels = try Rendered(of: Self.row(row, font: font, frames: Frames(), words: "Hxe"), scale: 4)
        let (words, circle) = try #require(Self.wordsAndCircle(in: pixels))
        let firstLine = try #require(Self.firstLine(of: words, in: pixels))
        let baseline = try #require(pixels.baseline(of: words, in: firstLine, isInk: Self.isInk))

        let lowercase = baseline - Double(font.xHeight) / 2
        let middle = try #require(Self.middle(of: circle, in: pixels))
        #expect(abs(middle - lowercase) <= 0.25, "circle at \(middle), lowercase letters at \(lowercase)")
    }

    @Test(arguments: [Font.body, .subheadline, .callout])
    func besideASizeTheCircleSitsOnTheMiddleOfItsFigures(font: Font) throws {
        let pixels = try Rendered(of: HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(verbatim: "471").font(font)
            InfoNote(name: "471", detail: nil).beside(font)
        }, scale: 4)
        let (figures, circle) = try #require(Self.wordsAndCircle(in: pixels))

        let middleOfTheFigures = try #require(Self.middle(of: figures, in: pixels))
        let middle = try #require(Self.middle(of: circle, in: pixels))
        #expect(abs(middle - middleOfTheFigures) <= 0.25, "circle at \(middle), the figures at \(middleOfTheFigures)")
    }

    @Test(arguments: [false, true])
    func aRemovalRowsNoteSitsOnTheMiddleOfItsSizesFigures(onTwoLines: Bool) throws {
        try Self.expectTheNoteOnTheFigures(width: 720, onTwoLines: onTwoLines, figures: .body)
    }

    // On macOS 26 a row learns that it is too narrow only after it is drawn once, so a single picture shows it wide.
    @available(macOS 27, *)
    @Test func aNarrowRemovalRowsNoteSitsOnTheMiddleOfItsSizesFigures() throws {
        try Self.expectTheNoteOnTheFigures(
            width: RemovalRow.compactBelow(hasKind: false) - 20, onTwoLines: false, figures: .caption
        )
    }

    @Test(arguments: [Font.body.weight(.semibold), .body, .callout])
    func aStateAndItsSymbolSitOnTheMiddleOfTheCapitalsBesideThem(font: Font) throws {
        let pixels = try Rendered(of: HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "Status")
            StatePill(title: "Installed", symbol: "checkmark.circle", tint: .green)
        }
        .font(font), scale: 4)

        // The words are drawn in black, the pill's fill in a light gray, and its words and then its symbol in a middle
        // gray.
        let isWord = { (gray: Int) in gray < 60 }
        let isState = { (gray: Int) in (60..<170).contains(gray) }
        let wordColumns = (0..<pixels.columns).filter { x in
            (0..<pixels.lines).contains { isWord(pixels.gray(x, $0)) }
        }
        let afterWords = try #require(wordColumns.max()) + 8
        let fillRows = (0..<pixels.lines).filter { y in
            (afterWords..<pixels.columns).contains { (200..<250).contains(pixels.gray($0, y)) }
        }
        let (top, bottom) = (try #require(fillRows.min()), try #require(fillRows.max()))
        let pill = top..<(bottom + 1)
        let runs = pixels.runs(in: afterWords..<pixels.columns, pill, isInk: isState)
        let symbol = try #require(runs.last)
        let wordsBaseline = try #require(pixels.baseline(of: wordColumns, in: 0..<pixels.lines, isInk: isWord))
        let stateBaseline = try #require(pixels.baseline(of: runs.dropLast().flatMap { $0 }, in: pill, isInk: isState))

        let capitals = wordsBaseline - font.capHeight / 2
        let middle = Double(top + bottom + 1) / 2 / pixels.scale
        #expect(abs(middle - capitals) <= 0.25, "the state at \(middle), the capitals beside it at \(capitals)")
        let ownCapitals = stateBaseline - Font.caption.capHeight / 2
        let symbolMiddle = try #require(Self.middle(of: symbol, in: pixels, isInk: isState))
        #expect(abs(symbolMiddle - ownCapitals) <= 0.25, "its symbol at \(symbolMiddle), its capitals at \(ownCapitals)")
    }

    @Test(arguments: [Font.caption, .callout, .body, .headline])
    func aStatusSymbolSitsOnTheMiddleOfTheCapitalsOfItsWords(font: Font) throws {
        let status = StatusLabel(title: Text(verbatim: "Hxe"), systemImage: "exclamationmark.circle", tint: .red)
            .font(font)
            .foregroundStyle(.black)
        let pixels = try Rendered(of: status, scale: 4)
        let (symbol, words) = try #require(Self.redSymbolAndBlackWords(in: pixels))
        let baseline = try #require(pixels.baseline(of: words, in: 0..<pixels.lines, isInk: { $0 < 100 }))

        let capitals = baseline - font.capHeight / 2
        let middle = try #require(Self.middle(of: symbol, in: pixels, isInk: { _ in true }, isRed: true))
        #expect(abs(middle - capitals) <= 0.25, "symbol at \(middle), capitals at \(capitals)")
    }

    @Test func aBadgesSymbolSitsOnTheMiddleOfTheCapitalsOfItsWords() throws {
        let badge = Badge(title: Text(verbatim: "Hxe"), systemImage: "questionmark.circle", tint: .red)
        let pixels = try Rendered(of: badge, scale: 4)
        let (symbol, words) = try #require(Self.redSymbolAndBlackWords(in: pixels, isWord: { (60..<170).contains($0) }))
        let baseline = try #require(
            pixels.baseline(of: words, in: 0..<pixels.lines, isInk: { (60..<170).contains($0) })
        )

        let capitals = baseline - Font.caption.capHeight / 2
        let middle = try #require(Self.middle(of: symbol, in: pixels, isInk: { _ in true }, isRed: true))
        #expect(abs(middle - capitals) <= 0.25, "symbol at \(middle), capitals at \(capitals)")
    }

    @Test(arguments: [Font.caption, .subheadline.weight(.semibold), .body, .title3, .title.bold()])
    func aMarkAsTallAsTheCapitalsBesideWordsSitsOnTheirMiddle(font: Font) throws {
        let (middle, baseline) = try Self.redMark(height: font.capHeight + 2, besideWordsIn: font)
        let capitals = baseline - font.capHeight / 2
        #expect(abs(middle - capitals) <= 0.25, "mark at \(middle), capitals at \(capitals)")
    }

    @Test(arguments: [Font.caption, .body, .title.bold()])
    func aMarkShorterThanTheCapitalsBesideWordsSitsOnTheMiddleOfTheLowercaseLetters(font: Font) throws {
        let (middle, baseline) = try Self.redMark(height: font.xHeight / 2, besideWordsIn: font)
        let lowercase = baseline - font.xHeight / 2
        #expect(abs(middle - lowercase) <= 0.25, "mark at \(middle), lowercase letters at \(lowercase)")
    }

    @Test(arguments: [Font.caption, .body])
    func aStatusIconStandsASpaceFromItsWords(font: Font) throws {
        let status = StatusLabel(title: Text(verbatim: "Installed"), systemImage: "checkmark.circle.fill", tint: .red)
            .font(font)
            .foregroundStyle(.black)
        let image = try #require(Self.render(status))
        let gap = try #require(Self.gapAfterTheRedIcon(in: image))

        #expect(gap <= 6, "\(gap) points between the icon and its words")
    }

    @Test func aBadgesIconStandsASpaceFromItsWords() throws {
        let badge = Badge(title: Text(verbatim: "Installed"), systemImage: "checkmark.circle.fill", tint: .red)
        let image = try #require(Self.render(badge))
        let gap = try #require(Self.gapAfterTheRedIcon(in: image))

        #expect(gap <= 6, "\(gap) points between the icon and its words")
    }

    @Test(arguments: noticeSymbols)
    func aNoticesSymbolStandsCloseToItsTitle(systemImage: String?) throws {
        let image = try #require(Self.render(Self.notice(systemImage)))
        let gap = try #require(Self.gapAfterTheRedIcon(in: image))

        #expect((3...10).contains(gap), "\(gap) points between the symbol and the title")
    }

    @Test func noticesWithDifferentSymbolsStartTheirTitlesAtOnePlace() throws {
        let starts = try noticeSymbols.map { systemImage in
            try #require(Self.render(Self.notice(systemImage)).flatMap(Self.wordsLeft))
        }

        #expect(Set(starts).count == 1, "titles start at \(starts)")
    }

    private final class Frames {
        var title = CGRect.zero
        var note = CGRect.zero
        var line = 0.0
    }

    private final class Rows: RowSelection {
        var selectedURLs: Set<URL> = []
    }

    /// The last mark after the path is the note, and the gray ink between them the size.
    private static func expectTheNoteOnTheFigures(width: CGFloat, onTwoLines: Bool, figures: Font) throws {
        let row = RemovalRow(
            url: URL(filePath: "/org.example/Something.app/Contents"), folder: onTwoLines ? "Folder" : nil,
            icon: .symbol("folder"), detail: "Why it is listed.", size: 4_000, selection: Rows(), isSelected: false
        )
        let pixels = try Rendered(of: row, width: width, scale: 4)
        let path = (0..<pixels.columns).filter { x in
            (0..<pixels.lines).contains { !pixels.isColored(x, $0) && pixels.gray(x, $0) < 60 }
        }
        let after = pixels.runs(in: (try #require(path.last) + 1)..<pixels.columns, 0..<pixels.lines, isInk: isInk)
        let note = try #require(after.last)
        let size = after.dropLast().flatMap(\.self)
        try #require(!size.isEmpty, "no size before the note: \(after.count) marks after the path")
        let baseline = try #require(pixels.baseline(of: size, in: 0..<pixels.lines, isInk: isInk))

        let middleOfTheFigures = baseline - Double(figures.capHeight) / 2
        let middle = try #require(Self.middle(of: note, in: pixels))
        #expect(abs(middle - middleOfTheFigures) <= 0.25, "note at \(middle), the figures at \(middleOfTheFigures)")
    }

    private static func row(_ row: Row, font: Font, frames: Frames, words: String = "Hxg") -> some View {
        let title = Text(verbatim: row == .twoLines ? "\(words)\n\(words)" : words)
            .background(GeometryReader { geometry in
                Color.clear.onAppear { frames.title = geometry.frame(in: .named("row")) }
            })
        let note = InfoNote(name: "Hxg", detail: nil)
            .background(GeometryReader { geometry in
                Color.clear.onAppear { frames.note = geometry.frame(in: .named("row")) }
            })
        return Group {
            switch row {
            case .middles:
                HStack(spacing: 5) { title; note }.font(font)
            case .baselines, .twoLines:
                HStack(alignment: .firstTextBaseline, spacing: 5) { title; note }.font(font)
            case .fontOnTheTitle:
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    title.font(font)
                    InfoNote(name: "Hxg", detail: nil).beside(font)
                        .background(GeometryReader { geometry in
                            Color.clear.onAppear { frames.note = geometry.frame(in: .named("row")) }
                        })
                }
            case .checkboxLine:
                HStack(alignment: .checkboxTitleLine, spacing: 5) { title.checkboxTitleLine(); note }.font(font)
            }
        }
        .coordinateSpace(.named("row"))
    }

    private static let isInk = { (gray: Int) in gray < 200 }

    private static func wordsAndCircle(in pixels: Rendered) -> (words: [Int], circle: [Int])? {
        let runs = pixels.runs(in: 0..<pixels.columns, 0..<pixels.lines, isInk: isInk)
        var groups: [[Int]] = []
        for run in runs {
            if let last = groups.last?.last, let first = run.first, Double(first - last - 1) < 2.6 * pixels.scale {
                groups[groups.count - 1] += run
            } else {
                groups.append(run)
            }
        }
        guard groups.count >= 2, let circle = groups.last else { return nil }
        return (groups.dropLast().flatMap(\.self), circle)
    }

    private static func firstLine(of columns: [Int], in pixels: Rendered) -> Range<Int>? {
        let inked = (0..<pixels.lines).map { y in columns.contains { isInk(pixels.gray($0, y)) } }
        guard let top = inked.firstIndex(of: true) else { return nil }
        return top..<(inked[top...].firstIndex(of: false) ?? pixels.lines)
    }

    private static func middle(of columns: [Int], in pixels: Rendered) -> Double? {
        middle(of: columns, in: pixels, isInk: isInk)
    }

    private static func middle(
        of columns: [Int], in pixels: Rendered, isInk: (Int) -> Bool, isRed: Bool = false
    ) -> Double? {
        let rows = (0..<pixels.lines).filter { y in
            columns.contains { isRed ? pixels.isRed($0, y) : isInk(pixels.gray($0, y)) }
        }
        guard let top = rows.first, let bottom = rows.last else { return nil }
        return Double(top + bottom + 1) / 2 / pixels.scale
    }

    private static func redMark(
        height: CGFloat, besideWordsIn font: Font
    ) throws -> (middle: Double, baseline: Double) {
        let pixels = try Rendered(of: HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: "Hxe").foregroundStyle(.black)
            Color.red.frame(width: 8, height: height).besideWords(in: font)
        }
        .font(font), scale: 4)
        let rows = 0..<pixels.lines
        let mark = (0..<pixels.columns).filter { x in rows.contains { pixels.isRed(x, $0) } }
        let words = (0..<pixels.columns).filter { x in
            rows.contains { !pixels.isRed(x, $0) && pixels.gray(x, $0) < 100 }
        }
        let baseline = try #require(pixels.baseline(of: words, in: rows, isInk: { $0 < 100 }))
        let middle = try #require(middle(of: mark, in: pixels, isInk: { _ in true }, isRed: true))
        return (middle, baseline)
    }

    private static func redSymbolAndBlackWords(
        in pixels: Rendered, isWord: (Int) -> Bool = { $0 < 100 }
    ) -> (symbol: [Int], words: [Int])? {
        let rows = 0..<pixels.lines
        let symbol = (0..<pixels.columns).filter { x in rows.contains { pixels.isRed(x, $0) } }
        guard let end = symbol.last else { return nil }
        let words = (end + 1..<pixels.columns).filter { x in
            rows.contains { !pixels.isRed(x, $0) && isWord(pixels.gray(x, $0)) }
        }
        return words.isEmpty ? nil : (symbol, words)
    }

    private static func lineHeight(of font: Font) -> Double? {
        let frames = Frames()
        _ = render(
            Text(verbatim: "Hxg")
                .font(font)
                .background(GeometryReader { geometry in
                    Color.clear.onAppear { frames.line = geometry.size.height }
                })
        )
        return frames.line > 0 ? frames.line : nil
    }

    private static func notice(_ systemImage: String?) -> some View {
        Notice(title: Text(verbatim: "Installed"), detail: nil, systemImage: systemImage) {}
            .frame(width: 320)
    }

    private static func render(_ view: some View) -> CGImage? {
        let renderer = ImageRenderer(content: view.padding(10).background(.white).environment(\.colorScheme, .light))
        renderer.scale = 4
        return renderer.cgImage
    }

    private static func gapAfterTheRedIcon(in image: CGImage) -> Double? {
        guard let found = columns(in: image), let iconRight = found.iconRight, found.wordsLeft > iconRight else {
            return nil
        }
        return Double(found.wordsLeft - iconRight - 1) / 4
    }

    private static func wordsLeft(in image: CGImage) -> Double? {
        columns(in: image).map { Double($0.wordsLeft) / 4 }
    }

    private static func columns(in image: CGImage) -> (iconRight: Int?, wordsLeft: Int)? {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var iconRight: Int?, wordsLeft = Int.max
        for y in 0..<height {
            for x in 0..<width {
                let at = (y * width + x) * 4
                let (red, green, blue) = (Int(pixels[at]), Int(pixels[at + 1]), Int(pixels[at + 2]))
                if red > 170, green < 90, blue < 90 { iconRight = max(iconRight ?? x, x) }
                let isGray = max(red, green, blue) < 200 && abs(red - green) < 25 && abs(green - blue) < 25
                if isGray { wordsLeft = min(wordsLeft, x) }
            }
        }
        return wordsLeft == .max ? nil : (iconRight, wordsLeft)
    }
}
