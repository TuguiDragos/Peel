import CryptoKit
import Darwin
import Foundation
import Synchronization

enum FileDigest {
    static let sampleLength = 64 * 1024
    private static let chunkLength = 1024 * 1024
    private static let concurrentReads = 4

    /// The files a scan could not read, as their reads failed, kept apart from one that changed or left since it was
    /// found, which a scan only leaves out. Reads run several at a time.
    final class Unread: Sendable {
        private let urls = Mutex<Set<URL>>([])

        func note(_ url: URL) {
            _ = urls.withLock { $0.insert(url) }
        }

        var all: [URL] {
            urls.withLock { $0.sorted { $0.path(percentEncoded: false) < $1.path(percentEncoded: false) } }
        }
    }

    static func isSampled(size: Int64) -> Bool {
        size > Int64(2 * sampleLength)
    }

    /// The bytes that reading these files in full will take, leaving out files whose full digest is remembered.
    static func bytesToRead(_ files: [(url: URL, identity: FileIdentity)], known: KnownDigests?) -> Int64 {
        files.filter { known?.forFile(at: $0.url, $0.identity)?.full(of: $0.identity) == nil }.map(\.identity.size)
            .cappedSum
    }

    /// Digests `items`, `concurrentReads` at a time, leaving out any that cannot be read. Each read runs as
    /// `BlockingWork`, so one that never answers holds no thread of the task's: once the task is canceled, the
    /// reads still under way are given up and no new read starts. With `place`, where each item is, a read on a disk
    /// that falls silent is given up too.
    static func many<Item: Sendable>(
        _ items: [Item],
        on place: (@Sendable (Item) -> URL)? = nil,
        digest: @escaping @Sendable (Item, _ isGivenUp: @escaping @Sendable () -> Bool) -> ContentDigest?,
        onCompletion: (Int) -> Void = { _ in }
    ) async -> [(item: Item, digest: ContentDigest)] {
        await withTaskGroup(of: (item: Item, digest: ContentDigest)?.self) { group in
            var pending = items.makeIterator()
            var results: [(item: Item, digest: ContentDigest)] = []
            var completed = 0
            for _ in 0..<concurrentReads {
                guard let item = pending.next() else { break }
                group.addTask { await read(item, on: place, digest) }
            }
            while let result = await group.next() {
                if let result {
                    results.append(result)
                }
                completed += 1
                onCompletion(completed)
                if !Task.isCancelled, let item = pending.next() {
                    group.addTask { await read(item, on: place, digest) }
                }
            }
            return results
        }
    }

    private static func read<Item: Sendable>(
        _ item: Item,
        on place: (@Sendable (Item) -> URL)?,
        _ digest: @escaping @Sendable (Item, _ isGivenUp: @escaping @Sendable () -> Bool) -> ContentDigest?
    ) async -> (item: Item, digest: ContentDigest)? {
        let read = if let place {
            await BlockingWork.run(onTheDiskOf: place(item)) { digest(item, $0) }
        } else {
            await BlockingWork.run { digest(item, $0) }
        }
        return (read ?? nil).map { (item: item, digest: $0) }
    }

    /// SHA-256 of the first and last `sampleLength` bytes, or of the whole file when it isn't longer than both.
    static func sample(
        of url: URL,
        identity: FileIdentity,
        known: KnownDigests? = nil,
        isGivenUp: () -> Bool = { false },
        unread: Unread? = nil
    ) -> ContentDigest? {
        let known = known?.forFile(at: url, identity)
        if let digest = known?.sample(of: identity) { return digest }
        // Each buffer is only as large as the read it serves, not `chunkLength`: this pass runs for every
        // candidate and reads at most 128 KiB of each.
        let digest = isSampled(size: identity.size)
            ? read(url, bufferLength: sampleLength, identity: identity, unread: unread) { descriptor, buffer, hasher in
                readFully(descriptor, count: sampleLength, offset: 0, buffer: buffer, into: &hasher)
                    && readFully(
                        descriptor,
                        count: sampleLength,
                        offset: identity.size - Int64(sampleLength),
                        buffer: buffer,
                        into: &hasher
                    )
            }
            : whole(url, identity: identity, isGivenUp: isGivenUp, unread: unread)
        if let digest { known?.keep(sample: digest, of: identity) }
        return digest
    }

    static func full(
        of url: URL,
        identity: FileIdentity,
        known: KnownDigests? = nil,
        isGivenUp: () -> Bool = { false },
        onRead: (Int) -> Void = { _ in },
        unread: Unread? = nil
    ) -> ContentDigest? {
        let known = known?.forFile(at: url, identity)
        if let digest = known?.full(of: identity) { return digest }
        let digest = whole(url, identity: identity, isGivenUp: isGivenUp, onRead: onRead, unread: unread)
        if let digest { known?.keep(full: digest, of: identity) }
        return digest
    }

    private static func whole(
        _ url: URL, identity: FileIdentity, isGivenUp: () -> Bool, onRead: (Int) -> Void = { _ in },
        unread: Unread? = nil
    ) -> ContentDigest? {
        read(
            url,
            bufferLength: Int(min(Int64(chunkLength), max(identity.size, 1))),
            identity: identity,
            unread: unread
        ) { descriptor, buffer, hasher in
            var offset: Int64 = 0
            while offset < identity.size {
                // This runs on `BlockingWork`'s queue, where no task is current and `Task.isCancelled` is always false.
                guard !isGivenUp() else { return false }
                let count = Int(min(Int64(buffer.count), identity.size - offset))
                guard readFully(descriptor, count: count, offset: offset, buffer: buffer, into: &hasher) else {
                    return false
                }
                offset += Int64(count)
                onRead(count)
            }
            return true
        }
    }

    /// Hashes the file at `url` through `body`, without following a link and without filling the file cache.
    /// Returns nil when it cannot be read, noted in `unread`, or when it does not match `identity` both before and
    /// after the read.
    private static func read(
        _ url: URL,
        bufferLength: Int = chunkLength,
        identity: FileIdentity,
        unread: Unread? = nil,
        body: (Int32, UnsafeMutableRawBufferPointer, inout SHA256) -> Bool
    ) -> ContentDigest? {
        // `O_NONBLOCK`: between the listing and this open, the path can become a pipe, and without the flag
        // opening a pipe can wait forever (`man 2 open`). The identity check below then refuses anything that is
        // not the expected file.
        let descriptor = open(url.path(percentEncoded: false), O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            // A name that left, or became a link, is a file that changed.
            if ![ENOENT, ENOTDIR, ELOOP].contains(errno) { unread?.note(url) }
            return nil
        }
        defer { close(descriptor) }
        _ = fcntl(descriptor, F_NOCACHE, 1)
        guard matches(descriptor, identity) else { return nil }

        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: max(bufferLength, 1), alignment: 1)
        defer { buffer.deallocate() }
        var hasher = SHA256()
        guard body(descriptor, buffer, &hasher) else {
            if matches(descriptor, identity) { unread?.note(url) }
            return nil
        }
        guard matches(descriptor, identity) else { return nil }
        return ContentDigest(hasher.finalize())
    }

    private static func matches(_ descriptor: Int32, _ identity: FileIdentity) -> Bool {
        var info = stat()
        return fstat(descriptor, &info) == 0 && FileIdentity(info) == identity
    }

    private static func readFully(
        _ descriptor: Int32,
        count: Int,
        offset: Int64,
        buffer: UnsafeMutableRawBufferPointer,
        into hasher: inout SHA256
    ) -> Bool {
        var done = 0
        while done < count {
            let result = pread(descriptor, buffer.baseAddress, count - done, offset + Int64(done))
            if result < 0, errno == EINTR { continue }
            guard result > 0 else { return false }
            hasher.update(bufferPointer: UnsafeRawBufferPointer(start: buffer.baseAddress, count: result))
            done += result
        }
        return true
    }
}
