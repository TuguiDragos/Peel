import AppKit
@testable import Peel
import SwiftUI
import Testing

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

    private static func render(_ view: some View) -> CGImage? {
        let renderer = ImageRenderer(content: view.padding(10).background(.white).environment(\.colorScheme, .light))
        renderer.scale = 4
        return renderer.cgImage
    }
}
