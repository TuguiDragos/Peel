import CoreServices
public import Foundation
import Synchronization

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
    /// is dropped. A task canceled while the watch waits for FSEvents gets a stream that has already ended.
    public static func changes(in folders: [URL]) async -> AsyncStream<Void> {
        await changes(in: folders, starting: FSEventStreamStart, orEvery: lookingAgain)
    }

    /// `start` starts an event stream. Apple says a stream ought always to start, and to fall back to looking at the
    /// folder again when it does not (`FSEventStreamStart`), so then a change is reported every `interval`.
    static func changes(
        in folders: [URL],
        starting start: @escaping @Sendable (FSEventStreamRef) -> Bool,
        orEvery interval: TimeInterval,
        making make: @escaping @Sendable (URL, FSEventStreamEventId, FSEventStreamContext) -> FSEventStreamRef? =
            stream(for:since:with:),
        asking latest: @escaping @Sendable () -> FSEventStreamEventId = FSEventsGetCurrentEventId,
        within budget: TimeInterval = FileSize.budget
    ) async -> AsyncStream<Void> {
        let (changes, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let listener = Listener(continuation)
        let watches = folders.map { _ in Watch(continuation: continuation, interval: interval) }
        let lateStart = LateStart(continuation: continuation, interval: interval)
        continuation.onTermination = { _ in
            lateStart.end()
            watches.forEach { $0.end() }
        }
        let beginWatching: @Sendable (FSEventStreamEventId) -> Void = { since in
            for (folder, watch) in zip(folders, watches) {
                Thread.detachNewThread {
                    let made = withExtendedLifetime(listener) { make(folder, since, Self.context(owning: listener)) }
                    watch.begin(with: made, starting: start)
                }
            }
        }
        // The latest event is asked of `fseventsd` on a thread of its own, so a service that does not answer holds no
        // caller. Each stream asks for what happens from then on, so a change made once this returns is heard too.
        let since = await SlowRead.answer(
            within: budget, discarding: { lateStart.came($0, then: beginWatching) }, { _ in latest() }
        )
        if Task.isCancelled {
            continuation.finish()
        } else if let since {
            beginWatching(since)
        } else {
            lateStart.looksAgainUntilItComes()
        }
        return changes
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

    /// A watch whose starting point FSEvents did not give within the budget: until it does, nothing watches the
    /// folders, so they count as changed every `interval`, and once more when it comes, as the streams start from it.
    private final class LateStart: Sendable {
        private struct State {
            var timer: (any DispatchSourceTimer)?
            var hasCome = false
            var hasEnded = false
        }

        private let state = Mutex(State())
        private let continuation: AsyncStream<Void>.Continuation
        private let interval: TimeInterval

        init(continuation: AsyncStream<Void>.Continuation, interval: TimeInterval) {
            self.continuation = continuation
            self.interval = interval
        }

        func looksAgainUntilItComes() {
            state.withLock { state in
                guard !state.hasCome, !state.hasEnded else { return }
                let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
                timer.schedule(deadline: .now() + interval, repeating: interval)
                timer.setEventHandler { [continuation] in continuation.yield() }
                timer.resume()
                state.timer = timer
            }
        }

        func came(_ since: FSEventStreamEventId, then beginWatching: (FSEventStreamEventId) -> Void) {
            let goesOn = state.withLock { state in
                guard !state.hasEnded else { return false }
                state.hasCome = true
                state.timer?.cancel()
                state.timer = nil
                return true
            }
            guard goesOn else { return }
            continuation.yield()
            beginWatching(since)
        }

        func end() {
            state.withLock { state in
                state.hasEnded = true
                state.timer?.cancel()
                state.timer = nil
            }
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
