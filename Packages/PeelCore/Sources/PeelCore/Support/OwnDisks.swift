import Foundation
internal import PeelPrivileged

/// The disks of macOS and of the home, which Peel asks right away. Any other can be a network disk that stopped
/// answering, and it would hold whoever asks.
struct OwnDisks {
    let mounts: MountTable
    private let own: [[String]]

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
        guard MountTable.holdsANetworkDisk() else { return nil }
        let disks = OwnDisks(), names = PathComponents.of(path)
        let place = followingALinkThere ? disks.end(of: path)
            : disks.end(of: "/" + names.dropLast().joined(separator: "/")) + "/" + (names.last ?? "")
        return disks.another(holding: place).flatMap { $0.isOnTheNetwork ? $0 : nil }
    }

    func mounted(in folder: String) -> Set<String> {
        let names = PathComponents.of(end(of: folder))
        return Set(mounts.mounts.lazy.filter { $0.place.dropLast() == names[...] }.compactMap(\.place.last))
    }

    func mountPoint(of path: String) -> String {
        "/" + mounts.place(holding: end(of: path)).joined(separator: "/")
    }
}
