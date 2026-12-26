import AppKit
import Foundation

/// An icon held as pixels, in light and in dark. macOS reads the icon of a file or an app again from its disk for each
/// size and look it has not drawn yet, which waits for good once that disk stopped answering.
struct IconPixels: Equatable {
    private static let sides: [CGFloat] = [16, 32, 64]

    private let light: [CGImage]
    private let dark: [CGImage]

    init(of icon: NSImage) {
        light = Self.drawn(icon, in: .aqua)
        dark = Self.drawn(icon, in: .darkAqua)
    }

    private static func drawn(_ icon: NSImage, in look: NSAppearance.Name) -> [CGImage] {
        var drawn: [CGImage] = []
        NSAppearance(named: look)?.performAsCurrentDrawingAppearance {
            for side in sides {
                let pixels = Int(side * 2)
                guard let context = CGContext(
                    data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4,
                    space: CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { continue }
                context.scaleBy(x: 2, y: 2)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                icon.draw(in: CGRect(x: 0, y: 0, width: side, height: side))
                NSGraphicsContext.restoreGraphicsState()
                if let image = context.makeImage() { drawn.append(image) }
            }
        }
        return drawn
    }

    var image: NSImage {
        let (light, dark) = (light, dark)
        return NSImage(size: NSSize(width: 64, height: 64), flipped: false) { frame in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let images = isDark ? dark : light, width = context.convertToDeviceSpace(frame).width
            guard let image = images.first(where: { CGFloat($0.width) >= width }) ?? images.last else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: frame)
            return true
        }
    }

    static func == (one: IconPixels, other: IconPixels) -> Bool {
        one.bytes == other.bytes
    }

    private var bytes: [Data?] {
        (light + dark).map { $0.dataProvider?.data as Data? }
    }
}
