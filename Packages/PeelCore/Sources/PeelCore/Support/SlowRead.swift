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
                return try FileManager.default.contentsOfDirectory(atPath: path)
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
        var next: [@Sendable () -> Void]
        /// True once a wait ran out of time, until the read under way comes back.
        var isSilent = false
    }

    private static let asking = Mutex<[String: Asking]>([:])

    /// For a test: no test can make a disk that never answers.
    @TaskLocal static var isSilent: @Sendable (_ place: String) -> Bool = { _ in false }

    /// `answer`, for a read about `place`, which waits for the ones before it, or nil at once while one of them ran out
    /// of time and has not come back: it would wait as long. One whose asker was stopped says nothing of the disk.
    static func answer<T: Sendable>(
        about place: String, within budget: TimeInterval = FileSize.budget, _ read: @escaping @Sendable () -> T
    ) async -> T? {
        guard !Task.isCancelled else { return nil }
        let answer = Answer<T>()
        guard ask(about: place, { if !answer.isGivenUp { answer.give(read()) } }) else { return nil }
        return await answer.wait(budget, runningOut: { noteSilence(of: place) })
    }

    /// The same of several places at once, for whoever cannot wait on a task: it holds its thread for `budget` at most.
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
        guard !isSilent(place) else { return false }
        let hasAThread: Bool? = asking.withLock { places in
            guard let known = places[place] else {
                places[place] = Asking(next: [read])
                return false
            }
            guard !known.isSilent else { return nil }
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

    /// The links among `names`, the entries of `folder`, whose disk does not answer: following one waits for good.
    static func silentLinks(among names: [String], in folder: URL) async -> Set<String> {
        let folder = PathPattern.comparablePath(of: folder)
        let links = names.filter { name in
            var info = stat()
            return lstat("\(folder)/\(name)", &info) == 0 && info.st_mode & S_IFMT == S_IFLNK
        }
        guard !links.isEmpty else { return [] }
        let silent = await links.concurrentMap(width: 16) { name in
            let link = "\(folder)/\(name)"
            return await answer(about: link) {
                var info = stat()
                return stat(link, &info)
            } == nil
        }
        return Set(zip(links, silent).filter(\.1).map(\.0))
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
        /// that gives the answer up, so it always comes before a late answer is turned away, and `runningOut` with it
        /// when the budget did.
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

        /// The answer if it has come, given up otherwise, for a wait timed elsewhere.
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
