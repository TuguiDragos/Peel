import Darwin
public import Foundation
internal import PeelPrivileged

public enum FileAccess {
    /// True when the current user can't move `url` to the Trash without administrator rights.
    public static func requiresPrivilegesToRemove(_ url: URL) -> Bool {
        ParentAccess(url.deletingLastPathComponent()).requiresPrivileges(toRemove: url)
    }

    /// True when the disk `url` is on is mounted to be read only, so nothing can move it, Finder and an administrator
    /// included: `access(2)` fails with `EROFS`.
    public static func isOnAReadOnlyDisk(_ url: URL) -> Bool {
        ParentAccess(url.deletingLastPathComponent()).isOnAReadOnlyDisk
    }

    /// True when macOS's privacy protection, rather than the permissions or a lock, keeps this process from
    /// changing `url`: `access(2)` then fails with `EPERM`, as it does for another developer's app while the process
    /// has no App Management. A lock fails with `EPERM` too, and the permissions with `EACCES`.
    public static func isProtectedByPrivacy(_ url: URL) -> Bool {
        let path = url.path(percentEncoded: false)
        let error = access(path, W_OK) == 0 ? writeErrorInsideAnApp(url) : errno
        return isProtectedByPrivacy(accessError: error, isLocked: isLocked(url))
    }

    /// What opening an app's `Info.plist` for writing answers, closed at once with nothing written, or nil for anything
    /// else: on macOS 27 `access(2)` lets through an app App Management keeps, such as one with Homebrew's quarantine,
    /// while opening one of its files for writing is refused. A locked `Info.plist` answers nothing.
    private static func writeErrorInsideAnApp(_ url: URL) -> Int32? {
        let plist = url.appending(path: "Contents/Info.plist")
        guard AppBundleLayout.isAnApp(url), !isLocked(plist) else { return nil }
        let descriptor = open(plist.path(percentEncoded: false), O_WRONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor < 0 else {
            close(descriptor)
            return nil
        }
        return errno
    }

    static func isProtectedByPrivacy(accessError: Int32?, isLocked: Bool) -> Bool {
        accessError == EPERM && !isLocked
    }

    public struct Closed: Sendable, Equatable {
        public var byPermissions: Int
        public var byPrivacy: Int
        public var mayOpenWithFullDiskAccess: Bool

        public init(byPermissions: Int = 0, byPrivacy: Int = 0, mayOpenWithFullDiskAccess: Bool = false) {
            self.byPermissions = byPermissions
            self.byPrivacy = byPrivacy
            self.mayOpenWithFullDiskAccess = mayOpenWithFullDiskAccess
        }
    }

    /// Those of `items` a scan has not given up on, so asking about them again waits for no silent disk.
    public static func answering(_ items: [URL]) -> [URL] {
        items.filter { !SlowRead.isStillAsked(about: $0) }
    }

    /// An item on a disk that does not answer within `budget` is not counted.
    @concurrent public static func closed(
        among items: [URL], within budget: TimeInterval = FileSize.budget
    ) async -> Closed {
        var counted = await closed(among: items, within: budget) { [listing = FullDiskAccess.listing] item in
            isClosedByItsPermissions(item) ? .permissions : listing(item)
        }
        counted.mayOpenWithFullDiskAccess = counted.byPrivacy > 0 && FullDiskAccess.mayBeMissing()
        return counted
    }

    static func closed(
        among items: [URL], within budget: TimeInterval,
        asking whatCloses: @escaping @Sendable (URL) -> FullDiskAccess.Refusal?
    ) async -> Closed {
        await withTaskGroup(of: FullDiskAccess.Refusal?.self) { group in
            for item in items {
                group.addTask {
                    await SlowRead.answer(about: PathPattern.comparablePath(of: item), within: budget) {
                        whatCloses(item)
                    } ?? nil
                }
            }
            return await group.reduce(into: Closed()) { closed, refusal in
                if refusal == .permissions { closed.byPermissions += 1 }
                if refusal == .privacy { closed.byPrivacy += 1 }
            }
        }
    }

    /// Whether the permissions keep this account from reading `url`: `access(2)` then fails with `EACCES`, while
    /// macOS's privacy protection, which Full Disk Access lifts, fails with `EPERM`. A folder is read by going in too.
    public static func isClosedByItsPermissions(_ url: URL) -> Bool {
        let path = url.path(percentEncoded: false)
        var info = stat()
        let needed = stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR ? R_OK | X_OK : R_OK
        return access(path, needed) != 0 && errno == EACCES
    }

    /// Whether `url` is there and this process may not read it, as a file only its owner reads (`access(2)`).
    static func isClosedToReading(_ url: URL) -> Bool {
        access(url.path(percentEncoded: false), R_OK) != 0 && (errno == EACCES || errno == EPERM)
    }

    /// The folder that kept Peel out of `folder`: `folder` itself when Peel can see it but not list it, or the folder
    /// around it Peel can't look into. Nil when nothing is there, or a file is, which hides nothing.
    static func refusedFolder(_ folder: URL) -> URL? {
        var info = stat()
        if stat(folder.path(percentEncoded: false), &info) == 0 {
            return info.st_mode & S_IFMT == S_IFDIR ? folder : nil
        }
        guard ![ENOENT, ENOTDIR, ELOOP].contains(errno) else { return nil }
        let around = folder.deletingLastPathComponent()
        return around.path(percentEncoded: false) == folder.path(percentEncoded: false) ? nil : refusedFolder(around)
    }

    static func isARealFolder(_ url: URL) -> Bool {
        var info = stat()
        // Without a slash at its end, which would make `lstat` follow a link.
        return lstat(PathPattern.comparablePath(of: url), &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }

    /// Whether `url` is locked (`chflags uchg` or `schg`), which blocks a move whatever the permissions say.
    static func isLocked(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0 else { return false }
        return info.st_flags & (UInt32(UF_IMMUTABLE) | UInt32(SF_IMMUTABLE)) != 0
    }

    /// Whether `url` is in `/Users/Shared`, which belongs to every account on this Mac.
    static func isSharedWithEveryone(_ url: URL) -> Bool {
        let path = PathPattern.comparablePath(of: url).lowercased()
        return ["/users/shared", "/system/volumes/data/users/shared"].contains {
            PathComponents.isPath(path, atOrInside: $0)
        }
    }

    /// Whether `url` is marked so that nothing removes or renames it (`SF_NOUNLINK`, `sys/stat.h`), so it can't go to
    /// the Trash, whoever asks.
    static func cannotBeRemoved(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0 else { return false }
        return info.st_flags & UInt32(SF_NOUNLINK) != 0
    }

    /// True when `url` itself is locked as Finder's Get Info locks it (`UF_IMMUTABLE`, `chflags(2)`): the file
    /// may not be changed until its owner takes the lock off.
    static func isLockedInFinder(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0 else { return false }
        return info.st_flags & UInt32(UF_IMMUTABLE) != 0
    }
}
