public import Darwin
public import Foundation

/// A regular file as it was when read: its device and inode, its size, and its times. Writing to the file
/// changes its modification and status change times, so the file read again after a write has a different identity.
public struct FileIdentity: Sendable, Hashable {
    public struct Link: Sendable, Hashable {
        let device: dev_t
        let inode: ino_t

        /// The device and inode of whatever is at `url`, a folder or a link included (a link is not followed).
        /// A move within the same volume keeps them.
        static func of(_ url: URL) -> Link? {
            var info = stat()
            guard lstat(url.path(percentEncoded: false), &info) == 0 else { return nil }
            return Link(device: info.st_dev, inode: info.st_ino)
        }

        /// The same for what `url` leads to, a link followed to its end.
        static func leadingTo(_ url: URL) -> Link? {
            var info = stat()
            guard stat(url.path(percentEncoded: false), &info) == 0 else { return nil }
            return Link(device: info.st_dev, inode: info.st_ino)
        }
    }

    let link: Link
    let size: Int64
    let modificationTime: Int
    let statusChangeTime: Int
    let creationTime: Int
    /// Built from the `timespec` fields, since `modificationTime` wraps for a date outside 1677 to 2262.
    let modificationDate: Date

    /// Whether the disk this was read on has left `url`: nothing is there, and the nearest folder above it that is
    /// there is on another disk, as when the disk was ejected.
    public func isOnADiskThatLeft(_ url: URL) -> Bool {
        var info = stat()
        var path = url.path(percentEncoded: false)
        guard lstat(path, &info) != 0, errno == ENOENT else { return false }
        repeat {
            path = (path as NSString).deletingLastPathComponent
            if lstat(path, &info) == 0 { return info.st_dev != link.device }
        } while path.count > 1
        return false
    }

    /// True when both describe the same file with the same contents, even if its metadata changed since.
    /// The status change time is left out: it also moves for `chmod`, `chown`, a rename (`stat(2)`) and an
    /// extended attribute, so adding a tag or opening the file in Finder changes it but not the contents.
    public func holdsTheSameContents(as other: FileIdentity) -> Bool {
        link == other.link && size == other.size && modificationTime == other.modificationTime
            && creationTime == other.creationTime
    }

    public init(_ info: stat) {
        link = Link(device: info.st_dev, inode: info.st_ino)
        size = info.st_size
        modificationTime = Self.nanoseconds(info.st_mtimespec)
        statusChangeTime = Self.nanoseconds(info.st_ctimespec)
        creationTime = Self.nanoseconds(info.st_birthtimespec)
        modificationDate = Date(
            timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
                + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000
        )
    }

    public static func of(_ url: URL) -> FileIdentity? {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return FileIdentity(info)
    }

    /// A name for what is at `url` now, a folder or a link included, that changes once it is edited or replaced. It is
    /// asked on a thread of its disk, since a row asks as it shows: nil when nothing is there or nothing answers.
    public static func stamp(of url: URL) async -> String? {
        let path = url.path(percentEncoded: false)
        return await SlowRead.answer(about: OwnDisks.held.mountPoint(of: path)) { () -> String? in
            var info = stat()
            guard lstat(path, &info) == 0 else { return nil }
            let edited = info.st_mtimespec
            return "\(path)\n\(info.st_dev) \(info.st_ino) \(info.st_size) \(edited.tv_sec) \(edited.tv_nsec)"
        } ?? nil
    }

    /// Nanoseconds since 1970, wrapping instead of trapping. An `Int` of nanoseconds only spans 1677 to 2262,
    /// and these times come from files Peel did not write (a network share can report an unset date as 1601).
    /// The value is only ever compared, so wrapping is safe.
    private static func nanoseconds(_ time: timespec) -> Int {
        time.tv_sec &* 1_000_000_000 &+ time.tv_nsec
    }
}

/// What an item is on the disk: its device and inode while it is there, and its path otherwise. Two spellings of
/// one path, another case on a disk that folds it or a slash at the end, name one item.
enum ItemKey: Hashable {
    case object(FileIdentity.Link)
    case path(String)

    init(_ url: URL) {
        self = FileIdentity.Link.of(url).map(ItemKey.object) ?? .path(PathPattern.comparablePath(of: url))
    }
}
