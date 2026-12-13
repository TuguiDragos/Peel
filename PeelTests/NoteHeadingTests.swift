import AppKit
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct NoteHeadingTests {
    private static let name = "com.example.application.code_sign_clone_probe"

    @Test func aNameTooLongForTheNoteFillsItsFirstLineRatherThanTakeAHyphen() throws {
        let heading = Text(verbatim: Self.name)
        let asAName = try Self.reachOfFirstLine(NoteCard(heading: heading, detail: nil, headingIsAName: true))
        let asWords = try Self.reachOfFirstLine(NoteCard(heading: heading, detail: nil))

        #expect(asAName > Double(NoteCard.width) - 40, "the name stops at \(asAName) of \(NoteCard.width)")
        #expect(asAName > asWords + 10, "words broke at \(asWords), the name at \(asAName)")
    }

    @Test func aPathTooLongForItsLineFillsItRatherThanTakeAHyphen() throws {
        let path = Text(verbatim: Self.name + "/Caches").font(.caption.monospaced())
        let asAName = try Self.reachOfFirstLine(path.typesetAsAName().frame(width: 204, alignment: .leading))
        let asWords = try Self.reachOfFirstLine(path.frame(width: 204, alignment: .leading))

        #expect(asAName > 204 - 30, "the path stops at \(asAName) of 204")
        #expect(asAName > asWords + 10, "words broke at \(asWords), the path at \(asAName)")
    }

    @Test func theNotesThatNameAnItemSayItIsAName() {
        #expect(InfoNote(name: "org.example.app", detail: nil, isAName: true).headingIsAName)
        #expect(!InfoNote(name: "Recommended", detail: nil).headingIsAName)
        #expect(ExplainingCheckbox.WhyNot(heading: "org.example.app", detail: "", headingIsAName: true).headingIsAName)
        #expect(AppRow.whyNotPicked("Example Browser").headingIsAName)
    }

    /// How far, in points, the ink of the first line of what `view` draws reaches from its left edge.
    private static func reachOfFirstLine(_ view: some View) throws -> Double {
        let renderer = ImageRenderer(content: view.fixedSize(horizontal: false, vertical: true).background(.white))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let rows = try #require((0..<height).first { y in (0..<width).contains { bytes[(y * width + $0) * 4] < 128 } })
        let line = rows..<min(height, rows + 24)
        let right = (0..<width).last { x in line.contains { bytes[($0 * width + x) * 4] < 128 } } ?? 0
        return Double(right) / 2
    }
}
