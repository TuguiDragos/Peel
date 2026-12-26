import Foundation
internal import PeelPrivileged
import Synchronization

/// The disks of macOS and of the home, which Peel asks right away. Any other can be a network disk that stopped
/// answering, and it would hold whoever asks.
struct OwnDisks {
    let mounts: MountTable
    fileprivate let own: [[String]]

    init(home: String = URL.homeDirectory.path(percentEncoded: false), mounts: MountTable = .now()) {
        self.mounts = mounts
        own = [home, "/"].map(mounts.place(holding:))
    }

    /// A link in `path` is not followed.
    func hold(_ path: String) -> Bool {
        mounts.isKnown && own.contains(mounts.place(holding: path))
    }

    /// A link in `path` is not followed.
    func another(holding path: String) -> MountTable.Mount? {
        guard mounts.isKnown, let mount = mounts.mount(holding: path), !own.contains(mount.place) else { return nil }
        return mount
    }

    /// Where `path` leads as far as these disks tell.
    func end(of path: String) -> String {
        FollowedPath.place(of: path, asking: hold)
    }

    /// The network disk `path` leads to, or is on when a link there is not followed: only such a disk falls silent.
    static func networkDisk(of path: String, followingALinkThere: Bool = true) -> MountTable.Mount? {
        Held.asked { $0.networkDisk(of: path, followingALinkThere: followingALinkThere) }
    }

    /// The disks as they were at most a second ago.
    static var held: OwnDisks { Held.asked { $0.disks } }

    /// The names in `folder`, named as the kernel names it, where a disk is mounted.
    func mounted(in folder: String) -> Set<String> {
        let names = PathComponents.of(folder)
        return Set(mounts.mounts.lazy.filter { $0.place.dropLast() == names[...] }.compactMap(\.place.last))
    }

    /// The disks and where folders lead, found once a second: a scan asks about item after item in the same folders.
    struct Held {
        /// Where a path leads, and the disk there when it is another one.
        private struct Place {
            let end: String
            let disk: MountTable.Mount?
        }

        private static let last = Mutex<Held?>(nil)

        let disks = OwnDisks()
        /// The disks mounted in each folder, by name.
        private let mounted: [String: [String: MountTable.Mount]]
        private let isAnyOnTheNetwork: Bool
        private let made = ContinuousClock.now
        private var folders: [String: Place] = [:]

        init() {
            let mounts = disks.mounts.mounts
            isAnyOnTheNetwork = mounts.contains(where: \.isOnTheNetwork)
            mounted = mounts.reduce(into: [:]) { mounted, mount in
                guard let name = mount.place.last else { return }
                mounted["/" + mount.place.dropLast().joined(separator: "/"), default: [:]][name] = mount
            }
        }

        static func asked<T: Sendable>(_ question: @Sendable (inout Held) -> T) -> T {
            guard MountTable.alsoMounted.isEmpty else {
                var held = Held()
                return question(&held)
            }
            return last.withLock { last in
                if last.map({ .now - $0.made > .seconds(1) || $0.folders.count > 1_000 }) ?? true { last = Held() }
                return question(&last!)
            }
        }

        mutating func networkDisk(of path: String, followingALinkThere: Bool = true) -> MountTable.Mount? {
            guard isAnyOnTheNetwork, path.hasPrefix("/") else { return nil }
            let disk = place(of: path, followingALinkThere: followingALinkThere).disk
            return disk?.isOnTheNetwork == true ? disk : nil
        }

        /// Found from the folder above, so a folder is asked about once, however much is in it.
        private mutating func place(of path: String, followingALinkThere: Bool) -> Place {
            let slash = path.utf8.lastIndex(of: UInt8(ascii: "/")) ?? path.startIndex
            let above = String(path[..<slash]), name = String(path.utf8[slash...].dropFirst()) ?? ""
            guard !name.isEmpty else {
                return above.isEmpty ? Place(end: "/", disk: nil) : place(of: above, followingALinkThere: true)
            }
            guard name != ".", name != ".." else { return followed(path) }
            let folder = known(above)
            let end = (folder.end == "/" ? "" : folder.end) + "/" + name
            if let disk = mounted[folder.end]?[name] {
                return Place(end: end, disk: disks.own.contains(disk.place) ? nil : disk)
            }
            guard followingALinkThere, folder.disk == nil, FollowedPath.link(at: end) != nil else {
                return Place(end: end, disk: folder.disk)
            }
            return followed(end)
        }

        private func followed(_ path: String) -> Place {
            let end = disks.end(of: path)
            return Place(end: end, disk: disks.another(holding: end))
        }

        private mutating func known(_ folder: String) -> Place {
            if let place = folders[folder] { return place }
            let place = place(of: folder, followingALinkThere: true)
            folders[folder] = place
            return place
        }
    }

    func mountPoint(of path: String) -> String {
        "/" + mounts.place(holding: end(of: path)).joined(separator: "/")
    }
}
