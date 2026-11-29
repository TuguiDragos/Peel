import AppKit
import SwiftUI

@MainActor
enum Ink {
    static func runs(of view: some View, width: CGFloat) -> [CGRect] {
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
