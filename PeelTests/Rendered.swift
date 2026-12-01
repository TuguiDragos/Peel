import AppKit
import SwiftUI
import Testing

/// A view drawn on white at twice its size in the light appearance, read pixel by pixel.
@MainActor
struct Rendered {
    let columns: Int
    let lines: Int
    private let bytes: [UInt8]

    init(of view: some View, width: CGFloat? = nil) throws {
        let renderer = ImageRenderer(
            content: view.frame(width: width).padding(20).background(.white).environment(\.colorScheme, .light)
        )
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        (columns, lines) = (image.width, image.height)
        var bytes = [UInt8](repeating: 255, count: columns * lines * 4)
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: &bytes, width: columns, height: lines, bitsPerComponent: 8, bytesPerRow: columns * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: lines))
        self.bytes = bytes
    }

    func gray(_ x: Int, _ y: Int) -> Int {
        let index = (y * columns + x) * 4
        return (Int(bytes[index]) + Int(bytes[index + 1]) + Int(bytes[index + 2])) / 3
    }

    /// True when the 6 by 6 pixels from (x, y) are all the light gray a badge is filled with, within a few levels of
    /// one another: the edge of a letter is never that wide and that tall at once.
    func isFill(x: Int, y: Int) -> Bool {
        guard x >= 0, y >= 0, x + 6 <= columns, y + 6 <= lines else { return false }
        var (least, most) = (255, 0)
        for row in y..<y + 6 {
            for column in x..<x + 6 {
                let value = gray(column, row)
                guard (200..<250).contains(value) else { return false }
                (least, most) = (min(least, value), max(most, value))
            }
        }
        return most - least <= 4
    }
}
