public import AppKit
public import Foundation
import Synchronization

/// The icons of files by path, built on any thread. `NSCache` lets them go when memory is short, since a row can build
/// one again.
public final class FileIconCache: Sendable {
    /// "You can add, remove, and query items in the cache from different threads" (`NSCache.h`).
    nonisolated(unsafe) private let held = NSCache<NSString, NSImage>()
    /// How often icons were let go. One being built meanwhile may show what macOS drew before, so it is not kept.
    private let timesForgotten = Mutex(0)
    private let make: @Sendable (URL) -> NSImage

    public init(limit: Int, make: @escaping @Sendable (URL) -> NSImage) {
        held.countLimit = limit
        self.make = make
    }

    public func icon(for url: URL) -> NSImage {
        let key = Self.key(of: url)
        if let icon = held.object(forKey: key) { return icon }
        let times = timesForgotten.withLock(\.self)
        let icon = make(url)
        timesForgotten.withLock { if $0 == times { held.setObject(icon, forKey: key) } }
        return icon
    }

    /// Keeps an icon of `url` once `draw` has drawn it, unless one is kept. `draw` gets an image that nothing else
    /// holds, since only one thread at a time may use one.
    func keep(_ url: URL, drawnBy draw: (NSImage) -> Void) {
        let key = Self.key(of: url)
        let times = timesForgotten.withLock(\.self)
        let icon = make(url)
        draw(icon)
        timesForgotten.withLock {
            if $0 == times, held.object(forKey: key) == nil { held.setObject(icon, forKey: key) }
        }
    }

    public func forget(_ urls: some Sequence<URL>) {
        timesForgotten.withLock { times in
            times += 1
            for url in urls { held.removeObject(forKey: Self.key(of: url)) }
        }
    }

    public func forgetAll() {
        timesForgotten.withLock { times in
            times += 1
            held.removeAllObjects()
        }
    }

    private static func key(of url: URL) -> NSString {
        url.path(percentEncoded: false) as NSString
    }
}
