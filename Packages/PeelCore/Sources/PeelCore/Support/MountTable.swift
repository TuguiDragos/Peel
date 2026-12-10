import Foundation
internal import PeelPrivileged

/// The file systems mounted now, as the kernel keeps them. They are read with `MNT_NOWAIT`, which asks none of them
/// (`getfsstat(2)`), so a server that stopped answering holds nothing up.
struct MountTable: Sendable {
    struct Mount: Sendable {
        let place: [String]
        let isTheAutomounters: Bool
    }

    let mounts: [Mount]

    static func now() -> MountTable {
        var buffer: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&buffer, MNT_NOWAIT)
        defer { free(buffer) }
        guard count > 0, let buffer else { return MountTable(mounts: []) }
        return MountTable(mounts: UnsafeBufferPointer(start: buffer, count: Int(count)).map { mount in
            Mount(
                place: PathComponents.of(text(of: mount.f_mntonname)),
                isTheAutomounters: text(of: mount.f_fstypename) == "autofs"
            )
        })
    }

    /// Whether the deepest file system holding `path` is only the automounter's trigger: the share it stands for is
    /// not mounted now, and a look there waits for its server and then answers that nothing is there.
    func isBehindAnUnmountedTrigger(_ path: String) -> Bool {
        let names = PathComponents.of(path)
        var deepest = -1
        var onlyTriggers = false
        for mount in mounts where mount.place.count <= names.count && names.starts(with: mount.place) {
            if mount.place.count > deepest {
                deepest = mount.place.count
                onlyTriggers = mount.isTheAutomounters
            } else if mount.place.count == deepest {
                onlyTriggers = onlyTriggers && mount.isTheAutomounters
            }
        }
        return onlyTriggers
    }

    private static func text<T>(of characters: T) -> String {
        withUnsafeBytes(of: characters) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
