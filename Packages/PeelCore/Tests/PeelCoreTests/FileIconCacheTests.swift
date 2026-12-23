import AppKit
import Foundation
import PeelCore
import Synchronization
import Testing

struct FileIconCacheTests {
    private static let file = URL(filePath: "/org.example/Report.pdf")

    /// A cache that counts what it builds, and lets something else happen while it does.
    private final class Built: Sendable {
        let count = Mutex(0)
        let meanwhile = Mutex<(@Sendable () -> Void)?>(nil)

        func cache() -> FileIconCache {
            FileIconCache(limit: 10) { _ in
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

    @Test func anIconBeingBuiltAsTheStyleChangesIsNotKept() {
        let built = Built(), cache = built.cache()
        built.meanwhile.withLock { $0 = { cache.forgetAll() } }
        let old = cache.icon(for: Self.file)
        #expect(cache.icon(for: Self.file) !== old)
        built.meanwhile.withLock { $0 = { cache.forget([Self.file]) } }
        cache.forgetAll()
        let replaced = cache.icon(for: Self.file)
        #expect(cache.icon(for: Self.file) !== replaced)
    }
}
