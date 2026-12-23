import AppKit
import SwiftUI
import Testing

/// A view drawn on white at twice its size, or `scale` times, in the light appearance, read pixel by pixel.
@MainActor
struct Rendered {
    let columns: Int
    let lines: Int
    let scale: CGFloat
    private let bytes: [UInt8]

    init(of view: some View, width: CGFloat? = nil, scale: CGFloat = 2) throws {
        let renderer = ImageRenderer(
            content: view.frame(width: width).padding(20).background(.white).environment(\.colorScheme, .light)
        )
        renderer.scale = scale
        try self.init(try #require(renderer.cgImage), scale: scale)
    }

    /// The view drawn in a window, since `ImageRenderer` draws a control of AppKit's, a checkbox, as a placeholder. It
    /// keeps to the top: the window rounds its height and would center it in what is left.
    init(inAWindowOf view: some View, width: CGFloat? = nil, scale: CGFloat = 2) throws {
        let host = NSHostingView(
            rootView: view.frame(width: width).padding(20).background(.white).environment(\.colorScheme, .light)
                .frame(maxHeight: .infinity, alignment: .top)
        )
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = ScaledWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.scale = scale
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        window.contentView = nil
        try #require(CGFloat(rep.pixelsWide) == host.bounds.width * scale, "the window drew at another scale")
        try self.init(try #require(rep.cgImage), scale: scale)
    }

    private init(_ image: CGImage, scale: CGFloat) throws {
        self.scale = scale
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

    /// Whether both show the same. The same words drawn again can come a level of gray apart: macOS 26 does so from
    /// the fourth time on.
    func looksLike(_ other: Rendered) -> Bool {
        (columns, lines) == (other.columns, other.lines)
            && zip(bytes, other.bytes).allSatisfy { abs(Int($0) - Int($1)) <= 1 }
    }

    func gray(_ x: Int, _ y: Int) -> Int {
        let index = (y * columns + x) * 4
        return (Int(bytes[index]) + Int(bytes[index + 1]) + Int(bytes[index + 2])) / 3
    }

    func color(_ x: Int, _ y: Int) -> (red: Int, green: Int, blue: Int) {
        let index = (y * columns + x) * 4
        return (Int(bytes[index]), Int(bytes[index + 1]), Int(bytes[index + 2]))
    }

    func isRed(_ x: Int, _ y: Int) -> Bool {
        let index = (y * columns + x) * 4
        return Int(bytes[index]) - max(Int(bytes[index + 1]), Int(bytes[index + 2])) > 40
    }

    func isColored(_ x: Int, _ y: Int) -> Bool {
        let index = (y * columns + x) * 4
        let channels = [Int(bytes[index]), Int(bytes[index + 1]), Int(bytes[index + 2])]
        return channels.max()! - channels.min()! > 40
    }

    /// The baseline in points: under the last row the letters fill, past which only round letters and descenders reach.
    func baseline(of columns: [Int], in rows: Range<Int>, isInk: (Int) -> Bool) -> Double? {
        let inked = rows.map { y in columns.count { isInk(gray($0, y)) } }
        guard let most = inked.max(), most > 0, let last = inked.lastIndex(where: { $0 * 10 >= most * 3 }) else {
            return nil
        }
        return Double(rows.lowerBound + last + 1) / scale
    }

    /// The inked columns in runs, apart where a point and a half takes nothing, as a capsule's symbol from its words.
    func runs(in columns: Range<Int>, _ rows: Range<Int>, isInk: (Int) -> Bool) -> [[Int]] {
        let inked = columns.filter { x in rows.contains { isInk(gray(x, $0)) } }
        var runs: [[Int]] = []
        for x in inked {
            if let last = runs.last?.last, CGFloat(x - last - 1) < 1.5 * scale {
                runs[runs.count - 1].append(x)
            } else {
                runs.append([x])
            }
        }
        return runs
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

final class ScaledWindow: NSWindow {
    var scale: CGFloat = 2

    override var backingScaleFactor: CGFloat {
        scale
    }
}

extension Font {
    var xHeight: CGFloat {
        CTFontGetXHeight(resolve(in: EnvironmentValues().fontResolutionContext).ctFont)
    }

    var capHeight: CGFloat {
        CTFontGetCapHeight(resolve(in: EnvironmentValues().fontResolutionContext).ctFont)
    }
}
