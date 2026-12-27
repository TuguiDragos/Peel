import Foundation
internal import PeelPrivileged

/// The file systems mounted now, as the kernel keeps them. They are read with `MNT_NOWAIT`, which asks none of them
/// (`getfsstat(2)`), so a server that stopped answering holds nothing up.
struct MountTable: Sendable {
    struct Mount: Sendable {
        let place: [String]
        let isTheAutomounters: Bool
        var isOnTheNetwork = false
        var isReadOnly = false
        var isHidden = false

        var path: String { "/" + place.joined(separator: "/") }
    }

    /// For a test: no test can mount a disk that never answers.
    @TaskLocal static var alsoMounted: [Mount] = []

    let mounts: [Mount]
    /// False when the kernel's table could not be read: then no place can be told from one on a share the automounter
    /// has not mounted.
    var isKnown = true

    static func now() -> MountTable {
        var buffer: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&buffer, MNT_NOWAIT)
        defer { free(buffer) }
        guard count > 0, let buffer else { return MountTable(mounts: [], isKnown: false) }
        return MountTable(mounts: UnsafeBufferPointer(start: buffer, count: Int(count)).map { mount in
            let isTheAutomounters = text(of: mount.f_fstypename) == "autofs"
            return Mount(
                place: PathComponents.of(text(of: mount.f_mntonname)), isTheAutomounters: isTheAutomounters,
                isOnTheNetwork: mount.f_flags & UInt32(MNT_LOCAL) == 0 && !isTheAutomounters,
                isReadOnly: mount.f_flags & UInt32(MNT_RDONLY) != 0,
                isHidden: mount.f_flags & UInt32(MNT_DONTBROWSE) != 0
            )
        } + alsoMounted)
    }

    /// Of several at one place, the one mounted last, which hides the others.
    func mount(holding path: String) -> Mount? {
        let names = PathComponents.of(path)
        return mounts.reduce(nil) { deepest, mount in
            let isDeeper = mount.place.count >= deepest?.place.count ?? 0
            return isDeeper && names.starts(with: mount.place) ? mount : deepest
        }
    }

    func place(holding path: String) -> [String] { mount(holding: path)?.place ?? [] }

    func hasAMount(at path: String) -> Bool {
        let names = PathComponents.of(path)
        return mounts.contains { $0.place == names }
    }

    /// Whether the deepest file system holding `path` is only the automounter's trigger: the share it stands for is
    /// not mounted now, and a look there waits for its server and then answers that nothing is there.
    func isBehindAnUnmountedTrigger(_ path: String) -> Bool {
        guard isKnown else { return true }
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
