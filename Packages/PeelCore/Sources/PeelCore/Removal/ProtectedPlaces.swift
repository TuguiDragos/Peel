import Darwin
import Foundation
internal import PeelPrivileged

/// What the disk says of the places the guard keeps. A link can lead one to a disk that never answers, and it is then
/// kept by name: the one written, and the one the link leads to.
struct ProtectedPlaces: Sendable {
    typealias Object = ProtectedObjects.Object

    private struct Answer: Sendable {
        let names: Set<String>
        let itself: Object?
        let target: Object?
    }

    private let behindALink: [String: Answer]
    /// Where the disks that did not answer are mounted, or every disk when that is not known.
    private let silentDisks: [[String]]

    init(_ paths: some Sequence<String>, home: String, mounts: () -> MountTable = MountTable.now) {
        var links = Links(home: home)
        var behind: [String: Set<String>] = [:]
        for path in paths {
            guard let link = links.first(onTheWayTo: path) else { continue }
            let onTheWay = ProtectedObjects.ancestors(of: path).prefix { $0.count >= link.count }
            behind[link, default: []].formUnion([path] + onTheWay)
        }
        let found = behind.keys.sorted()
        let read = SlowRead.answersNow(about: found) { [behind] link in
            Dictionary(uniqueKeysWithValues: behind[link, default: []].map { path in
                (path, Answer(
                    names: Self.names(of: path), itself: ProtectedObjects.object(at: path, followingLinks: false),
                    target: ProtectedObjects.object(at: path, followingLinks: true)
                ))
            })
        }
        var answers: [String: Answer] = [:]
        var silent: [[String]] = []
        for (link, read) in zip(found, read) {
            let known = read ?? {
                let mounts = mounts()
                let own = [mounts.place(holding: home), mounts.place(holding: "/")]
                let end = FollowedPath.place(of: link) { mounts.isKnown && own.contains(mounts.place(holding: $0)) }
                let disk = end == link ? [] : mounts.place(holding: end)
                if end == link || !own.contains(disk) { silent.append(disk) }
                return Self.byName(behind[link, default: []], behind: link, leadingTo: end)
            }()
            answers.merge(known) { answer, _ in answer }
        }
        behindALink = answers
        silentDisks = silent
    }

    /// Whether `path` is on a disk that did not say what else of it the guard keeps, so nothing there moves.
    func isOnASilentDisk(_ path: String) -> Bool {
        !silentDisks.isEmpty && silentDisks.contains { PathComponents.of(path).starts(with: $0) }
    }

    /// Every lower-cased spelling of `path`, as written and as located on disk. A home kept on another disk is
    /// reached through a link, and Spotlight names files by the disk they are on, so both forms must match.
    func names(of path: String) -> Set<String> {
        behindALink[path]?.names ?? Self.names(of: path)
    }

    func object(at path: String, followingLinks: Bool) -> Object? {
        guard let answer = behindALink[path] else {
            return ProtectedObjects.object(at: path, followingLinks: followingLinks)
        }
        return followingLinks ? answer.target : answer.itself
    }

    private static func names(of path: String) -> Set<String> {
        let path = RemovalGuard.normalized(path)
        var names = ProtectedData.spellings(of: path)
        if let located = PathPattern.locatedWithoutOpening(path), located != path {
            names.formUnion(ProtectedData.spellings(of: located))
        }
        return names
    }

    private static func byName(_ places: Set<String>, behind link: String, leadingTo end: String) -> [String: Answer] {
        let depth = PathComponents.of(link).count
        return Dictionary(uniqueKeysWithValues: places.map { path in
            let written = PathComponents.of(path)
            let names = [["/" + written.joined(separator: "/")], [end] + written.dropFirst(depth)]
            return (path, Answer(
                names: ProtectedData.spellings(named: Set(names.map { $0.joined(separator: "/") })),
                itself: written.count == depth ? ProtectedObjects.object(at: link, followingLinks: false) : nil,
                target: nil
            ))
        })
    }

    private struct Links {
        private enum Way {
            case clear
            case missing
            case link(String)
        }

        private var known: [String: Way]

        /// A home can be reached through a link itself, and macOS links its own three into `/private`, on its own disk.
        init(home: String) {
            known = ["/": .clear, "/var": .clear, "/tmp": .clear, "/etc": .clear]
            known[Self.named(home)] = .clear
        }

        mutating func first(onTheWayTo path: String) -> String? {
            if case .link(let link) = way(to: Self.named(path)) { link } else { nil }
        }

        private mutating func way(to place: String) -> Way {
            if let way = known[place] { return way }
            var way = way(to: (place as NSString).deletingLastPathComponent)
            if case .clear = way {
                var info = stat()
                let isThere = lstat(place, &info) == 0
                way = !isThere ? .missing : info.st_mode & S_IFMT == S_IFLNK ? .link(place) : .clear
            }
            known[place] = way
            return way
        }

        private static func named(_ path: String) -> String {
            path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        }
    }
}
