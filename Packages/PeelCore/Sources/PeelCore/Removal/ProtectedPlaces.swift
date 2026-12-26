import Darwin
import Foundation
internal import PeelPrivileged

/// What the disk says of the places the guard keeps. A link can lead one to a disk that never answers, and one can be
/// mounted on the way to it: the place is then kept by name, the one written and the one a link leads to.
struct ProtectedPlaces: Sendable {
    typealias Object = ProtectedObjects.Object

    private struct Answer: Sendable {
        let names: Set<String>
        let itself: Object?
        let target: Object?
    }

    private let elsewhere: [String: Answer]
    /// Where the disks that did not answer are mounted, or every disk when that is not known.
    private let silentDisks: [[String]]
    private let home: String

    init(_ paths: some Sequence<String>, home: String, mounts: MountTable = .now()) {
        self.home = home
        let disks = OwnDisks(home: home, mounts: mounts)
        var ways = Ways(home: home, disks: disks)
        var behind: [String: Set<String>] = [:]
        for path in paths {
            guard let turn = ways.turn(onTheWayTo: path) else { continue }
            let onTheWay = ProtectedObjects.ancestors(of: path).prefix { $0.count >= turn.count }
            behind[turn, default: []].formUnion([path] + onTheWay)
        }
        let found = behind.keys.sorted()
        let read = SlowRead.answersNow(about: found) { [behind] turn in
            Dictionary(uniqueKeysWithValues: behind[turn, default: []].map { path in
                (path, Answer(
                    names: Self.names(of: path), itself: ProtectedObjects.object(at: path, followingLinks: false),
                    target: ProtectedObjects.object(at: path, followingLinks: true)
                ))
            })
        }
        var answers: [String: Answer] = [:]
        var silent: [[String]] = []
        for (turn, read) in zip(found, read) {
            let known = read ?? {
                let end = disks.end(of: turn)
                if let disk = disks.another(holding: end) {
                    silent.append(disk.place)
                } else if end == turn {
                    silent.append([])
                }
                return Self.byName(behind[turn, default: []], behind: turn, leadingTo: end)
            }()
            answers.merge(known) { answer, _ in answer }
        }
        elsewhere = answers
        silentDisks = silent
    }

    /// Whether `path` is on a disk that does not answer now, or did not say what else of it the guard keeps, so nothing
    /// there moves. Only the disks of macOS and of the home are read to tell where `path` leads.
    func isOnASilentDisk(_ path: String) -> Bool {
        if OwnDisks.networkDisk(of: path).map(SlowRead.isSilentNow) == true { return true }
        guard !silentDisks.isEmpty else { return false }
        let names = PathComponents.of(OwnDisks(home: home).end(of: path))
        return silentDisks.contains { names.starts(with: $0) }
    }

    /// Every lower-cased spelling of `path`, as written and as located on disk. A home kept on another disk is
    /// reached through a link, and Spotlight names files by the disk they are on, so both forms must match.
    func names(of path: String) -> Set<String> {
        elsewhere[path]?.names ?? Self.names(of: path)
    }

    func object(at path: String, followingLinks: Bool) -> Object? {
        guard let answer = elsewhere[path] else {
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

    private static func byName(_ places: Set<String>, behind turn: String, leadingTo end: String) -> [String: Answer] {
        let depth = PathComponents.of(turn).count
        let itself = FollowedPath.link(at: turn) == nil ? nil : ProtectedObjects.object(at: turn, followingLinks: false)
        return Dictionary(uniqueKeysWithValues: places.map { path in
            let written = PathComponents.of(path)
            let names = [["/" + written.joined(separator: "/")], [end] + written.dropFirst(depth)]
            return (path, Answer(
                names: ProtectedData.spellings(named: Set(names.map { $0.joined(separator: "/") })),
                itself: written.count == depth ? itself : nil, target: nil
            ))
        })
    }

    private struct Ways {
        private enum Way {
            /// With where it leads as the kernel names it, as the table of mounts does.
            case clear(String)
            case missing
            /// From the first link on it, or the first place another disk is mounted.
            case elsewhere(String)
        }

        private let disks: OwnDisks
        private var known: [String: Way]

        /// A home can be reached through a link itself, and macOS links its own three into `/private`, on its own disk.
        init(home: String, disks: OwnDisks) {
            self.disks = disks
            known = [:]
            for place in ["/", "/var", "/tmp", "/etc", Self.named(home)] { known[place] = .clear(disks.end(of: place)) }
        }

        mutating func turn(onTheWayTo path: String) -> String? {
            if case .elsewhere(let turn) = way(to: Self.named(path)) { turn } else { nil }
        }

        private mutating func way(to place: String) -> Way {
            if let way = known[place] { return way }
            var way = way(to: (place as NSString).deletingLastPathComponent)
            if case .clear(let folder) = way {
                let real = (folder == "/" ? "" : folder) + "/" + (place as NSString).lastPathComponent
                way = disks.mounts.hasAMount(at: real) ? .elsewhere(place) : Self.way(at: place, named: real)
            }
            known[place] = way
            return way
        }

        private static func way(at place: String, named real: String) -> Way {
            var info = stat()
            guard lstat(place, &info) == 0 else { return .missing }
            return info.st_mode & S_IFMT == S_IFLNK ? .elsewhere(place) : .clear(real)
        }

        private static func named(_ path: String) -> String {
            path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        }
    }
}
