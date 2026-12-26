import Darwin
import Foundation
internal import PeelPrivileged
import Synchronization

/// Where the links on the way to a path lead, without waiting for good for a disk that stopped answering.
enum FollowedPath {
    /// How far following a path has come: the path itself, with the links met so far followed.
    private final class Learned: Sendable {
        private let path: Mutex<String>

        init(_ path: String) { self.path = Mutex(path) }

        var value: String {
            get { path.withLock { $0 } }
            set { path.withLock { $0 = newValue } }
        }
    }

    private struct State {
        /// Where each path led when it was last followed to its end.
        var known: [String: String] = [:]
        /// The paths whose wait ended before their disk answered, each with a thread that still asks it: no other one
        /// is started for the same path.
        var stillAsked: [String: Learned] = [:]
        var lateAnswerCount = 0
        var followers: [UUID: AsyncStream<Void>.Continuation] = [:]

        func places(of path: String, asking learned: Learned) -> Set<String> {
            Set([learned.value, known[path]].compactMap(\.self))
        }
    }

    private static let state = Mutex(State())

    /// Where `path` leads once every link on its way is followed. When a disk on the way doesn't answer within
    /// `budget`: with the links before that disk followed, which already name the place on it, and where the path led
    /// the last time.
    static func places(
        of path: String, within budget: TimeInterval,
        reading link: @escaping @Sendable (_ path: String) -> String? = link(at:)
    ) async -> Set<String> {
        if let places = placesWhileAsked(path) { return places }
        let learned = Learned(path)
        let followed = await SlowRead.answer(
            within: budget,
            givingUp: { state.withLock { $0.stillAsked[path] = learned } },
            discarding: { late in
                let followers = state.withLock { state in
                    state.known[path] = late
                    if state.stillAsked[path] === learned { state.stillAsked[path] = nil }
                    state.lateAnswerCount += 1
                    return Array(state.followers.values)
                }
                followers.forEach { $0.yield() }
            }
        ) { _ in follow(path, reading: link, learned) }
        return state.withLock { state in
            guard let followed else { return state.places(of: path, asking: learned) }
            state.known[path] = followed
            return [followed]
        }
    }

    /// Where `path` leads as far as the folders `isAsked` takes say: past them, only its names are followed.
    static func place(of path: String, asking isAsked: (String) -> Bool) -> String {
        follow(path, reading: { isAsked($0) ? link(at: $0) : nil }, Learned(path))
    }

    /// The same for whoever can't wait on a task: asked right away, but of no disk that is still being asked.
    static func placesNow(of path: String) -> Set<String> {
        placesWhileAsked(path) ?? [follow(path, reading: link(at:), Learned(path))]
    }

    private static func placesWhileAsked(_ path: String) -> Set<String>? {
        state.withLock { state in state.stillAsked[path].map { state.places(of: path, asking: $0) } }
    }

    static func placesKnown(of path: String) -> Set<String> {
        state.withLock { Set([$0.known[path]].compactMap(\.self)) }
    }

    static var lateAnswerCount: Int { state.withLock { $0.lateAnswerCount } }

    static func lateAnswers() -> AsyncStream<Void> {
        let (answers, follower) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        follower.onTermination = { _ in state.withLock { $0.followers[id] = nil } }
        state.withLock { $0.followers[id] = follower }
        return answers
    }

    /// Follows `path` name by name, as the kernel does, and notes where each link leads before asking the disk there.
    private static func follow(_ path: String, reading link: (String) -> String?, _ learned: Learned) -> String {
        var ahead = Array(PathComponents.of(path).reversed())
        var behind: [String] = []
        var links = 0
        while let name = ahead.popLast() {
            if name == "." { continue }
            if name == ".." {
                _ = behind.popLast()
                continue
            }
            behind.append(name)
            guard let target = link("/" + behind.joined(separator: "/")) else { continue }
            links += 1
            guard links <= MAXSYMLINKS else { return path }
            behind = target.hasPrefix("/") ? [] : behind.dropLast()
            ahead += PathComponents.of(target).reversed()
            learned.value = "/" + (behind + ahead.reversed()).joined(separator: "/")
        }
        return "/" + behind.joined(separator: "/")
    }

    /// Where the link at `path` leads, or nil when it is no link. `readlink(2)` follows nothing.
    static func link(at path: String) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let count = readlink(path, &buffer, buffer.count)
        guard count > 0 else { return nil }
        return String(decoding: buffer.prefix(count).map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
}
