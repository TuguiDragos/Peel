import CoreServices
public import Foundation

/// Reports changes in folders. Apps are installed and removed while Peel is open, so a list read only at
/// launch would soon be out of date.
public enum FolderWatch {
    /// A burst of changes is one change: macOS gathers them for this long before it says anything.
    private static let latency: CFTimeInterval = 1
    /// How often, in seconds, the folders count as changed when macOS cannot watch them.
    private static let lookingAgain: TimeInterval = 60

    /// Yields a value whenever something changes anywhere under `folders`, subfolders included, since the
    /// catalog finds apps a few folders down (`/Applications/Setapp/Foo.app`). A folder that does not exist yet
    /// (`~/Applications` on a new Mac) is watched from the moment it is created. The watch ends when the stream
    /// is dropped.
    public static func changes(in folders: [URL]) -> AsyncStream<Void> {
        changes(in: folders, starting: FSEventStreamStart, orEvery: lookingAgain)
    }

    /// `start` starts an event stream. Apple says a stream ought always to start, and to fall back to looking at the
    /// folder again when it does not (`FSEventStreamStart`), so then a change is reported every `interval`.
    static func changes(
        in folders: [URL],
        starting start: @escaping @Sendable (FSEventStreamRef) -> Bool,
        orEvery interval: TimeInterval,
        making make: @escaping @Sendable (URL, FSEventStreamEventId, FSEventStreamContext) -> FSEventStreamRef? =
            stream(for:since:with:)
    ) -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            // Each stream asks for what happens from now on, so a change made while it is being made is heard too.
            let since = FSEventsGetCurrentEventId()
            let listener = Listener(continuation)
            let watches = folders.map { _ in Watch(continuation: continuation, interval: interval) }
            continuation.onTermination = { _ in watches.forEach { $0.end() } }
            for (folder, watch) in zip(folders, watches) {
                Thread.detachNewThread {
                    let made = withExtendedLifetime(listener) { make(folder, since, Self.context(owning: listener)) }
                    watch.begin(with: made, starting: start)
                }
            }
        }
    }

    /// The event stream of one folder from the event `since`, which tells `context`'s listener of each change.
    static func stream(
        for folder: URL, since: FSEventStreamEventId, with context: FSEventStreamContext
    ) -> FSEventStreamRef? {
        var context = context
        // FSEvents keeps past events under the names the kernel gives, so a folder reached through a link is named so.
        let path = folder.path(percentEncoded: false)
        return FSEventStreamCreate(
            nil,
            { _, info, count, _, flags, _ in
                guard let info else { return }
                // The end of the events from before the stream began is no change of its own.
                let marksOnlyTheEnd = (0..<count).allSatisfy {
                    flags[$0] & FSEventStreamEventFlags(kFSEventStreamEventFlagHistoryDone) != 0
                }
                guard !marksOnlyTheEnd else { return }
                Unmanaged<Listener>.fromOpaque(info).takeUnretainedValue().continuation.yield()
            },
            &context,
            [PathPattern.locatedWithoutOpening(path) ?? path] as CFArray,
            since,
            latency,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot)
        )
    }

    /// A context through which the stream keeps `info` until the stream is deallocated. Stopping, invalidating and
    /// releasing a stream wait for no callback, while the stream itself lives until a callback already running
    /// returns, so what the callback uses must go with the stream and not before.
    static func context(owning info: AnyObject) -> FSEventStreamContext {
        FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(info).toOpaque(),
            retain: { info in
                guard let info else { return nil }
                _ = Unmanaged<AnyObject>.fromOpaque(info).retain()
                return info
            },
            release: { info in
                guard let info else { return }
                Unmanaged<AnyObject>.fromOpaque(info).release()
            },
            copyDescription: nil
        )
    }

    private final class Listener: Sendable {
        let continuation: AsyncStream<Void>.Continuation

        init(_ continuation: AsyncStream<Void>.Continuation) {
            self.continuation = continuation
        }
    }

    /// One folder's event stream: made on a thread of its own, since making one waits for the folder's disk, and run
    /// on `queue`, where `end()` waits its turn without holding whoever ends the watch.
    private final class Watch: @unchecked Sendable {
        private let queue = DispatchQueue(label: "com.tuguidragos.Peel.FolderWatch")
        private let continuation: AsyncStream<Void>.Continuation
        private let interval: TimeInterval
        // Read and written on `queue` alone.
        private var stream: FSEventStreamRef?
        private var isStarted = false
        private var isEnded = false
        private var timer: (any DispatchSourceTimer)?

        init(continuation: AsyncStream<Void>.Continuation, interval: TimeInterval) {
            self.continuation = continuation
            self.interval = interval
        }

        func begin(with made: FSEventStreamRef?, starting start: @escaping @Sendable (FSEventStreamRef) -> Bool) {
            nonisolated(unsafe) let made = made
            queue.async { [self] in
                guard !isEnded else {
                    // `FSEventStreamInvalidate` is only for a stream given a queue.
                    if let made { FSEventStreamRelease(made) }
                    return
                }
                guard let made else { return lookAgain() }
                FSEventStreamSetDispatchQueue(made, DispatchQueue.global(qos: .utility))
                stream = made
                isStarted = start(made)
                if !isStarted {
                    letTheStreamGo()
                    lookAgain()
                }
            }
        }

        func end() {
            queue.async { [self] in
                isEnded = true
                letTheStreamGo()
                timer?.cancel()
                timer = nil
            }
        }

        /// Only a stream that started is stopped, as `FSEventStreamStop` requires.
        private func letTheStreamGo() {
            guard let stream else { return }
            if isStarted { FSEventStreamStop(stream) }
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
            isStarted = false
        }

        private func lookAgain() {
            let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
            timer.schedule(deadline: .now() + interval, repeating: interval)
            timer.setEventHandler { [continuation] in continuation.yield() }
            timer.resume()
            self.timer = timer
        }
    }
}
