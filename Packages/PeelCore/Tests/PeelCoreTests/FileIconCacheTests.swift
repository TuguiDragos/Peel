import AppKit
import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct FileIconCacheTests {
    private static let file = URL(filePath: "/org.example/Report.pdf")
    private static let elsewhere = URL(filePath: "/Volumes/org.example.NAS/Report.pdf")

    /// A cache that counts what it builds, and lets something else happen while it does.
    private final class Built: Sendable {
        let count = Mutex(0)
        let meanwhile = Mutex<(@Sendable () -> Void)?>(nil)

        func cache() -> FileIconCache {
            FileIconCache(limit: 10, isOnAnOwnDisk: { $0 != FileIconCacheTests.elsewhere }) { _ in
                self.count.withLock { $0 += 1 }
                self.meanwhile.withLock { let run = $0; $0 = nil; return run }?()
                return NSImage(size: NSSize(width: 16, height: 16))
            }
        }
    }

    @Test func anIconIsBuiltOnceUntilItIsForgotten() {
        let built = Built(), cache = built.cache()
        let first = cache.icon(for: Self.file)
        #expect(cache.icon(for: Self.file) === first)
        cache.forget([Self.file])
        #expect(cache.icon(for: Self.file) !== first)
        cache.forgetAll()
        _ = cache.icon(for: Self.file)
        #expect(built.count.withLock(\.self) == 3)
    }

    @Test func anIconIsHeldByNothingElseWhileItIsDrawn() {
        let cache = Built().cache()
        var drawn: [NSImage] = [], ofARow: NSImage?
        cache.keep(Self.file) { icon in
            drawn.append(icon)
            ofARow = cache.icon(for: Self.file)
        }
        #expect(drawn.count == 1)
        #expect(ofARow !== drawn.first, "a row got an image another thread was drawing")
        #expect(cache.icon(for: Self.file) === ofARow)
    }

    @Test func anIconIsKeptOnceItIsDrawn() {
        let cache = Built().cache()
        var drawn: NSImage?
        cache.keep(Self.file) { drawn = $0 }
        #expect(cache.icon(for: Self.file) === drawn)
    }

    @Test func theIconARowHoldsIsNeverDrawnBeforehand() {
        let cache = Built().cache()
        let ofARow = cache.icon(for: Self.file)
        var drawn: NSImage?
        cache.keep(Self.file) { drawn = $0 }
        #expect(drawn !== ofARow)
        #expect(cache.icon(for: Self.file) === ofARow)
    }

    @Test func aDiskThatMayNotAnswerIsNotAskedWhereTheRowDraws() {
        let built = Built(), cache = built.cache()
        var drawn: NSImage?

        #expect(cache.icon(for: Self.elsewhere) == nil)
        cache.keep(Self.elsewhere) { drawn = $0 }

        #expect(drawn != nil, "the icon of its kind, which the row shows first, was not drawn")
        #expect(cache.icon(for: Self.elsewhere) == nil)
        #expect(built.count.withLock(\.self) == 0)
    }

    @Test func anIconBeingBuiltAsTheStyleChangesIsNotKept() {
        let built = Built(), cache = built.cache()
        built.meanwhile.withLock { $0 = { cache.forgetAll() } }
        let old = cache.icon(for: Self.file)
        #expect(cache.icon(for: Self.file) !== old)
        built.meanwhile.withLock { $0 = { cache.forget([Self.file]) } }
        cache.forgetAll()
        let replaced = cache.icon(for: Self.file)
        #expect(cache.icon(for: Self.file) !== replaced)
        cache.forgetAll()
        var drawn: NSImage?
        cache.keep(Self.file) { drawn = $0; cache.forgetAll() }
        #expect(cache.icon(for: Self.file) !== drawn)
    }
}
