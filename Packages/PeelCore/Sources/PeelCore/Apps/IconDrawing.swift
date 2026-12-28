public import AppKit
public import Foundation
internal import UniformTypeIdentifiers

/// Draws icons before a row asks for them on the main thread. macOS draws an icon once for each size, whichever image
/// of it is asked, and all threads share the drawing (Apple, Threading Programming Guide, NSImage Restrictions).
public struct IconDrawing: Sendable {
    let sides: [CGFloat]
    let scales: Set<CGFloat>
    /// Any thread may read it, since nothing in an appearance can be changed (`NSAppearance.h`).
    nonisolated(unsafe) let look: NSAppearance

    /// For images `sides` points wide on displays of `scales`, in the appearance `look`.
    public init(sides: [CGFloat], scales: Set<CGFloat>, look: NSAppearance) {
        self.sides = sides
        self.scales = scales
        self.look = look
    }

    /// Asks for `image` as SwiftUI does for an `Image` of these sides, so its own question finds the drawing made.
    public func draw(_ image: NSImage) {
        look.performAsCurrentDrawingAppearance {
            for side in sides {
                for scale in scales {
                    var frame = CGRect(x: 0, y: 0, width: side, height: side)
                    let toDisplay = NSAffineTransform()
                    toDisplay.scale(by: scale)
                    _ = image.cgImage(forProposedRect: &frame, context: nil, hints: [.ctm: toDisplay])
                }
            }
        }
    }

    /// Draws the icon of each of `files` and keeps it in `icons`, on a thread of its own, for no longer than `budget`:
    /// macOS draws one at a time, and a disk may not answer.
    public func draw(_ files: [URL], within budget: TimeInterval, into icons: FileIconCache) async {
        _ = await SlowRead.answer(within: budget, quality: .userInitiated) { isGivenUp in
            for file in files where !isGivenUp() { icons.keep(file, drawnBy: draw) }
        }
    }

    /// Draws the icon of each of `apps` on a thread of its own, for no longer than `budget`. No image is kept: the one
    /// a row holds finds the drawing made.
    public func draw(apps: [URL], within budget: TimeInterval) async {
        _ = await SlowRead.answer(within: budget, quality: .userInitiated) { isGivenUp in
            for app in apps where !isGivenUp() && AppInspector.isOnAnOwnDisk(app) {
                autoreleasepool { draw(AppInspector.icon(ofAppAt: app)) }
            }
        }
    }

    /// Whether only an ending that means nothing sets a folder apart, such as the Chrome of com.google.Chrome. macOS
    /// shows it as any folder, yet draws its icon again for each such ending.
    public static func looksLikeAnyFolder(_ url: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.contentTypeKey, .isPackageKey, .isUserImmutableKey, .isSystemImmutableKey]
        let path = url.path(percentEncoded: false)
        guard !url.pathExtension.isEmpty, let values = try? url.resourceValues(forKeys: keys),
              values.contentType == .folder, values.isPackage == false,
              // A folder that is locked, or closed to this account, wears a badge.
              values.isUserImmutable == false, values.isSystemImmutable == false, access(path, R_OK) == 0
        else { return false }
        // The ninth byte of the Finder information tells of an icon of its own, kHasCustomIcon (`Finder.h`).
        var information = [UInt8](repeating: 0, count: 32)
        return getxattr(path, XATTR_FINDERINFO_NAME, &information, 32, 0, XATTR_NOFOLLOW) != 32
            || information[8] & 0x04 == 0
    }
}
