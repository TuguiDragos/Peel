import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

struct PutBackThroughTheHelperTests {
    @Test func noRequestGoesAfterOneTheHelperLeftUnanswered() async throws {
        let directory = try TemporaryDirectory()
        let trash = try directory.directory("home/.Trash")
        let locked = try directory.directory("home/Library/org.example.locked")
        let first = try directory.file("home/Library/org.example.locked/first", contents: Data("first".utf8))
        let middle = try directory.file("home/Library/org.example.open/middle", contents: Data("middle".utf8))
        let last = try directory.file("home/Library/org.example.locked/last", contents: Data("last".utf8))
        let sent = Mutex<[[URL]]>([])
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ),
            putBackThroughHelper: (isEnabled: { true }, restore: { items in
                sent.withLock { $0.append(items.map(\.originalURL)) }
                let left = items.map { _ in PrivilegedHelper.saidNothing }
                return PrivilegedHelper.PutBack(left: left, wasAnswered: false)
            })
        ) { url in
            let destination = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
        let trashed = await service.trash([first, middle, last]).trashed
        let moved = [first, middle, last].compactMap { place in trashed.first { $0.originalURL == place } }
        let path = locked.path(percentEncoded: false)
        #expect(chmod(path, 0o555) == 0)
        defer { chmod(path, 0o755) }

        let result = await service.restore(moved, canUseHelper: true)

        #expect(sent.withLock { $0 } == [[first]])
        #expect(result.failures == [
            .failed(PrivilegedHelper.saidNothing), nil, .failed(HelperRefusal.ranOutOfTime.rawValue),
        ])
        #expect(middle.isThere)
    }
}
