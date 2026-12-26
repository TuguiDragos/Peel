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

    /// Where `path` leads as far as these disks tell.
    func end(of path: String) -> String {
        FollowedPath.place(of: path, asking: hold)
    }

    func mountPoint(of path: String) -> String {
        "/" + mounts.place(holding: end(of: path)).joined(separator: "/")
    }
}
