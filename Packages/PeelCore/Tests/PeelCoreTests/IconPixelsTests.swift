import AppKit
import Foundation
@testable import PeelCore
import Synchronization
import Testing
import UniformTypeIdentifiers

struct IconPixelsTests {
    private final class Drawn: Sendable {
        let count = Mutex(0)
    }

    /// White in light and black in dark, it counts how often it is drawn.
    private static func icon(counting drawn: Drawn) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { frame in
            drawn.count.withLock { $0 += 1 }
            let isDark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            (isDark ? NSColor.black : NSColor.white).setFill()
            frame.fill()
            return true
        }
    }

    private static func brightness(of image: NSImage, side: CGFloat, in look: NSAppearance.Name) throws -> CGFloat {
        var made: CGImage?
        try #require(NSAppearance(named: look)).performAsCurrentDrawingAppearance {
            var frame = CGRect(x: 0, y: 0, width: side, height: side)
            made = image.cgImage(forProposedRect: &frame, context: nil, hints: nil)
        }
        let bitmap = NSBitmapImageRep(cgImage: try #require(made))
        let middle = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))
        return try #require(middle.usingColorSpace(.genericGray)).whiteComponent
    }

    @Test func anIconHeldAsPixelsIsNeverAskedForAgain() throws {
        let drawn = Drawn()
        let image = IconPixels(of: Self.icon(counting: drawn)).image
        let times = drawn.count.withLock { $0 }

        for side in [16.0, 18, 44, 64, 128] {
            #expect(try Self.brightness(of: image, side: side, in: .aqua) > 0.9)
            #expect(try Self.brightness(of: image, side: side, in: .darkAqua) < 0.1)
        }

        #expect(drawn.count.withLock { $0 } == times)
    }

    @Test func iconsDrawnAlikeAreTheSame() {
        let workspace = NSWorkspace.shared
        #expect(IconPixels(of: workspace.icon(for: .pdf)) == IconPixels(of: workspace.icon(for: .pdf)))
        #expect(IconPixels(of: workspace.icon(for: .pdf)) != IconPixels(of: workspace.icon(for: .folder)))
    }
}
