import Darwin
import Foundation
internal import PeelPrivileged
import Synchronization

/// Runs a read that may never return on a thread of its own, and stops waiting for it when the budget runs out,
/// the way `FileSize` walks a folder. Nil means no answer, never an empty folder.
enum SlowRead {
    /// The names in the folder at `url`: empty for anything that is not there or is not a folder, and nil when
    /// what it holds is not known: macOS refused to list it, it holds more than a scan reads, the listing failed any
    /// other way, the read did not come back in time, or the task was canceled.
    static func names(in url: URL, within budget: TimeInterval = FileSize.budget) async -> [String]? {
        let path = url.path(percentEncoded: false)
        let listed: [String]?? = await answer(within: budget) { _ in
            if let count = FolderEntries.count(at: path), count > ScanReads.entryLimit { return nil }
            do {
                return try FolderEntries.names(at: path)
            } catch {
                return holdsNothing(path) ? [] : nil
            }
        }
        return listed ?? nil
    }

    /// Whether `path` is not there or is not a folder, as `stat` tells. Foundation reports a link that leads back
    /// to itself as a missing file too, and that one is there.
    private static func holdsNothing(_ path: String) -> Bool {
        var info = stat()
        guard stat(path, &info) == 0 else { return errno == ENOENT || errno == ENOTDIR }
        return info.st_mode & S_IFMT != S_IFDIR
    }

    /// Runs `read` on a thread of its own, of `quality` when one is given, and returns its answer, or nil when it does
    /// not come within `budget` or the task is canceled. With no budget only the cancellation ends the wait. A read
    /// that works in steps can check `isGivenUp` and stop once nobody waits, and an answer that comes once nobody
    /// waits goes to `discarding`, for one that holds something to close.
    static func answer<T: Sendable>(
        within budget: TimeInterval?,
        quality: QualityOfService? = nil,
        while isAsked: @escaping @Sendable () -> Bool = AppDataQuestion.isOnScreen,
        givingUp: @escaping @Sendable () -> Void = {},
        discarding: @escaping @Sendable (T) -> Void = { _ in },
        _ read: @escaping @Sendable (_ isGivenUp: @escaping @Sendable () -> Bool) -> T
    ) async -> T? {
        guard !Task.isCancelled else { return nil }
        let answer = Answer<T>()
        let thread = Thread {
            let value = read { answer.isGivenUp }
            if !answer.give(value) { discarding(value) }
        }
        thread.stackSize = 512 * 1_024
        if let quality { thread.qualityOfService = quality }
        thread.start()
        return await answer.wait(budget, while: isAsked, givingUp: givingUp)
    }

    /// The reads about one place, one at a time on one thread: a disk that never answers costs one, whoever asks.
    private struct Asking {
        let disk: String?
        var next: [@Sendable () -> Void]
        var isSilent = false
    }

    private static let asking = Mutex<[String: Asking]>([:])

    /// For a test: no test can make a disk that never answers.
    @TaskLocal static var isSilent: @Sendable (_ place: String) -> Bool = { _ in false }

    /// Nil at once while an earlier read about `place` ran out of time and has not come back: it would wait as long.
    static func answer<T: Sendable>(
        about place: String, within budget: TimeInterval = FileSize.budget, _ read: @escaping @Sendable () -> T
    ) async -> T? {
        guard !Task.isCancelled else { return nil }
        let answer = Answer<T>()
        guard ask(about: place, { if !answer.isGivenUp { answer.give(read()) } }) else { return nil }
        return await answer.wait(budget, runningOut: { noteSilence(of: place) })
    }

    /// The same about what is at `url`, read at once on a disk of the Mac's own, which never falls silent.
    static func answer<T: Sendable>(onTheDiskOf url: URL, _ read: @escaping @Sendable () -> T) async -> T? {
        guard url.networkDisk != nil else { return read() }
        return await answer(about: PathPattern.comparablePath(of: url), read)
    }

    /// For whoever cannot wait on a task: it holds its thread for `budget` at most.
    static func answersNow<T: Sendable>(
        about places: [String], within budget: TimeInterval = FileSize.budget, _ read: @escaping @Sendable (String) -> T
    ) -> [T?] {
        let every = DispatchGroup()
        let asked = places.map { place -> Answer<T>? in
            let answer = Answer<T>()
            every.enter()
            let isAsked = ask(about: place) {
                if !answer.isGivenUp { answer.give(read(place)) }
                every.leave()
            }
            guard isAsked else {
                every.leave()
                return nil
            }
            return answer
        }
        _ = every.wait(timeout: .now() + budget)
        return zip(places, asked).map { place, answer in answer?.now { noteSilence(of: place) } }
    }

    static func isStillAsked(about url: URL) -> Bool {
        let place = PathPattern.comparablePath(of: url)
        return isSilent(place) || asking.withLock { $0[place]?.isSilent == true }
    }

    private static func ask(about place: String, _ read: @escaping @Sendable () -> Void) -> Bool {
        let disk = OwnDisks.networkDisk(of: place)
        guard !isSilent(place), disk.map({ isSilent($0.path) }) != true else { return false }
        let read = { @Sendable in
            guard let disk else { return read() }
            wait(for: disk)
            $askedDisk.withValue(disk.path, operation: read)
        }
        let hasAThread: Bool? = asking.withLock { places in
            let isKnownSilent = places.contains { asked, asking in
                asking.isSilent && (asked == place || disk != nil && asking.disk == disk?.path)
            }
            guard !isKnownSilent else { return nil }
            guard places[place] != nil else {
                places[place] = Asking(disk: disk?.path, next: [read])
                return false
            }
            places[place]?.next.append(read)
            return true
        }
        guard hasAThread == false else { return hasAThread != nil }
        let thread = Thread {
            while let read = nextRead(about: place) { autoreleasepool { read() } }
        }
        thread.stackSize = 512 * 1_024
        thread.qualityOfService = .userInitiated
        thread.start()
        return true
    }

    private static func nextRead(about place: String) -> (@Sendable () -> Void)? {
        asking.withLock { places in
            places[place]?.isSilent = false
            guard places[place]?.next.isEmpty == false else {
                places[place] = nil
                return nil
            }
            return places[place]?.next.removeFirst()
        }
    }

    private static func noteSilence(of place: String) {
        asking.withLock { $0[place]?.isSilent = true }
    }

    /// macOS answers from memory for a server that is gone (`nfs_getattrcache`), so a name nobody has is asked about.
    private static func wait(for disk: MountTable.Mount) {
        var info = stat()
        _ = lstat("\(disk.path)/.\(UUID().uuidString)", &info)
        lastAnswers.withLock { $0[disk.path] = .now }
    }

    final class DisksAsked {
        private var waiting: [(disk: String, answer: Answer<Void>)] = []
        private var isAnyKnownSilent = false
        private let end = ContinuousClock.now + .seconds(FileSize.budget)

        init(_ table: MountTable) {
            for disk in table.mounts where !disk.isTheAutomounters {
                let answer = Answer<Void>()
                let isAsked = ask(about: disk.path) {
                    var info = stat()
                    _ = lstat("\(disk.path)/.\(UUID().uuidString)", &info)
                    answer.give(())
                }
                if isAsked { waiting.append((disk.path, answer)) } else { isAnyKnownSilent = true }
            }
        }

        /// Nil while a disk may still answer.
        var isAnySilent: Bool? {
            guard !isAnyKnownSilent else { return true }
            waiting.removeAll { $0.answer.hasCome }
            guard !waiting.isEmpty else { return false }
            guard .now >= end else { return nil }
            for (disk, _) in waiting { noteSilence(of: disk) }
            isAnyKnownSilent = true
            return true
        }
    }

    static func silentEntries(among names: [String], in folder: URL) async -> Set<String> {
        let folder = PathPattern.comparablePath(of: folder)
        let links = Set(names.filter { FollowedPath.link(at: "\(folder)/\($0)") != nil })
        let disks = OwnDisks.held, real = disks.end(of: folder)
        let mounted = disks.mounted(in: real)
        guard !links.isEmpty || !mounted.isEmpty else { return [] }
        var others: [String: [String]] = [:]
        for name in names where links.contains(name) || mounted.contains(name) {
            let entry = "\(real)/\(name)", place = links.contains(name) ? disks.end(of: entry) : entry
            guard let disk = disks.another(holding: place) else { continue }
            others[disk.path, default: []].append(name)
        }
        let silent = await Array(others).concurrentMap(width: 16) { place, names in
            await answer(about: place) {
                // A local disk can be an image on a server that is gone, and a link can lead on to another disk still.
                var info = stat()
                for name in names { _ = stat("\(real)/\(name)", &info) }
            } == nil ? names : []
        }
        return Set(silent.flatMap(\.self))
    }

    private static let lastAnswers = Mutex<[String: ContinuousClock.Instant]>([:])
    /// The disk that has just answered, for the read about it that follows, which would otherwise wait for itself.
    @TaskLocal private static var askedDisk: String?

    /// A disk that answered in the last second is not asked again, so many items on it cost a question now and then.
    static func isSilentNow(_ disk: MountTable.Mount) -> Bool {
        isSilent(disk, unlessHeardWithin: .seconds(1))
    }

    static func isSilent(_ disk: MountTable.Mount, unlessHeardWithin time: Duration) -> Bool {
        isKnownSilent(disk, unlessHeardWithin: time) ?? (answersNow(about: [disk.path], { _ in })[0] == nil)
    }

    /// For whoever can wait on a task.
    static func fellSilent(_ disk: MountTable.Mount) async -> Bool {
        if let isSilent = isKnownSilent(disk, unlessHeardWithin: .seconds(1)) { return isSilent }
        return await answer(about: disk.path, {}) == nil
    }

    private static func isKnownSilent(_ disk: MountTable.Mount, unlessHeardWithin time: Duration) -> Bool? {
        let place = disk.path
        guard !isSilent(place) else { return true }
        guard askedDisk != place else { return false }
        return lastAnswers.withLock { $0[place] }.flatMap { .now - $0 < time ? false : nil }
    }

    /// Its one waiter is woken once: by the answer, by the end of the budget, or by its own cancellation.
    final class Answer<T: Sendable>: Sendable {
        private struct State {
            var value: T?
            var waiter: CheckedContinuation<Void, Never>?
            var isWoken = false
            /// True when the waiter was woken before the answer came. Whatever the read gives after that is
            /// dropped, since a read that stops when told returns only part of the answer.
            var isGivenUp = false
        }

        private let state = Mutex(State())

        var isGivenUp: Bool {
            state.withLock { $0.isGivenUp }
        }

        var hasCome: Bool {
            state.withLock { $0.value != nil }
        }

        /// Hands `value` to the waiter, and false when the waiter was woken before it came, so nobody takes it.
        @discardableResult
        func give(_ value: T) -> Bool {
            let (taken, waiter) = state.withLock { state -> (Bool, CheckedContinuation<Void, Never>?) in
                guard !state.isGivenUp else { return (false, nil) }
                state.value = value
                defer { state.waiter = nil }
                return (true, state.waiter)
            }
            waiter?.resume()
            return taken
        }

        /// With no `budget`, only the answer or the task's cancellation wakes the waiter. `givingUp` runs in the step
        /// that gives the answer up, so it always comes before a late answer is turned away.
        func wait(
            _ budget: TimeInterval?,
            while isAsked: @escaping @Sendable () -> Bool = AppDataQuestion.isOnScreen,
            givingUp: @escaping @Sendable () -> Void = {}, runningOut: @escaping @Sendable () -> Void = {}
        ) async -> T? {
            await withTaskCancellationHandler {
                await withCheckedContinuation { continuation in
                    let goesOnWaiting = state.withLock { state in
                        guard state.value == nil, !state.isWoken else { return false }
                        state.waiter = continuation
                        return true
                    }
                    guard goesOnWaiting else { return continuation.resume() }
                    guard let budget else { return }
                    ReadBudget.end(
                        after: budget, while: isAsked,
                        isWaiting: { self.state.withLock { $0.value == nil && !$0.isWoken } }
                    ) {
                        self.wake {
                            givingUp()
                            runningOut()
                        }
                    }
                }
            } onCancel: {
                wake(givingUp)
            }
            return state.withLock { $0.isGivenUp ? nil : $0.value }
        }

        func now(givingUp: @Sendable () -> Void) -> T? {
            wake(givingUp)
            return state.withLock { $0.isGivenUp ? nil : $0.value }
        }

        private func wake(_ givingUp: @Sendable () -> Void) {
            let waiter = state.withLock { state in
                state.isWoken = true
                if state.value == nil, !state.isGivenUp {
                    state.isGivenUp = true
                    givingUp()
                }
                defer { state.waiter = nil }
                return state.waiter
            }
            waiter?.resume()
        }
    }
}
