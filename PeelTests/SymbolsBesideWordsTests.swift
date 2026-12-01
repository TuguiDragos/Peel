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
    func theCircleSitsOnTheMiddleOfTheFirstLineBesideIt(row: Row, font: Font) throws {
        let frames = Frames()
        _ = Self.render(Self.row(row, font: font, frames: frames))
        let lineHeight = try #require(Self.lineHeight(of: font))
        let firstLineMiddle = frames.title.minY + lineHeight / 2

        #expect(abs(frames.note.midY - firstLineMiddle) <= 0.25, "circle at \(frames.note.midY), line at \(firstLineMiddle)")
    }

    @Test(arguments: [Font.body.weight(.semibold), .body, .callout])
    func aStatePillSitsOnTheMiddleOfTheLowercaseLettersBesideIt(font: Font) throws {
        let pixels = try Rendered(of: HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "Status")
            StatePill(title: "Installed", symbol: "checkmark.circle", tint: .green)
        }
        .font(font))

        // The words are drawn in black, the pill's fill in a light gray and its own words in a middle gray.
        let wordColumns = (0..<pixels.columns).filter { x in (0..<pixels.lines).contains { pixels.gray(x, $0) < 60 } }
        let inked = (0..<pixels.lines).map { y in wordColumns.count { pixels.gray($0, y) < 60 } }
        // The baseline is under the last row the letters fill, below which only the round letters reach a little.
        let lastFull = try #require(inked.lastIndex { $0 * 10 >= (inked.max() ?? 0) * 3 })
        let afterWords = try #require(wordColumns.max()) + 4
        let fillRows = (0..<pixels.lines).filter { y in
            (afterWords..<pixels.columns).contains { (200..<250).contains(pixels.gray($0, y)) }
        }
        let (top, bottom) = (try #require(fillRows.min()), try #require(fillRows.max()))
        let xHeight = CTFontGetXHeight(font.resolve(in: EnvironmentValues().fontResolutionContext).ctFont)

        let expected = Double(lastFull + 1) / 2 - xHeight / 2
        let middle = Double(top + bottom + 1) / 4
        #expect(abs(middle - expected) <= 0.75, "pill middle \(middle), lowercase middle \(expected)")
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

    private static func row(_ row: Row, font: Font, frames: Frames) -> some View {
        let title = Text(verbatim: row == .twoLines ? "Hxg\nHxg" : "Hxg")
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
