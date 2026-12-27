import Darwin
import Foundation

/// Whether the user can take an item out of a folder, judged from the folder's permissions and the item's
/// owner. Of the file flags only a folder's lock is read: a locked item needs no administrator, its move fails, and
/// the move says it is locked.
struct ParentAccess {
    let isWritable: Bool
    /// True when the folder is on a disk mounted to be read only (`access(2)` fails with `EROFS`), where nobody can
    /// move anything, an administrator included.
    let isOnAReadOnlyDisk: Bool
    /// macOS keeps no Trash on a disk that is not local, unless the home folder is on it: Finder deletes there at once.
    let hasATrash: Bool
    /// Nothing directly in a folder locked in Finder leaves it, whoever asks.
    let isLocked: Bool
    /// Who owns the folder, when it is sticky.
    let stickyOwner: uid_t?

    init(_ url: URL) {
        let path = url.path(percentEncoded: false)
        var info = stat()
        let answer = access(path, W_OK)
        isWritable = answer == 0
        isOnAReadOnlyDisk = answer != 0 && errno == EROFS
        hasATrash = OwnDisks.networkDisk(of: PathPattern.comparablePath(of: url)) == nil
        let isThere = stat(path, &info) == 0
        isLocked = isThere && info.st_flags & UInt32(UF_IMMUTABLE) != 0
        stickyOwner = isThere && info.st_mode & S_ISVTX != 0 ? info.st_uid : nil
    }

    /// False for what an administrator can't move either.
    func requiresPrivileges(toRemove url: URL) -> Bool {
        requiresPrivileges(toRemove: url, whose: Self.status(of: url))
    }

    private func requiresPrivileges(toRemove url: URL, whose status: stat?) -> Bool {
        guard whyNobodyCanMove(whose: status) == nil else { return false }
        guard isWritable else { return true }
        guard let status else { return false }
        if let stickyOwner,
           Self.stickyFolderKeeps(itemOwnedBy: status.st_uid, folderOwnedBy: stickyOwner, from: getuid()) {
            return true
        }
        // The system's own lock keeps an administrator out too.
        let isLocked = status.st_flags & UInt32(SF_IMMUTABLE) != 0
        guard status.st_mode & S_IFMT == S_IFDIR else { return false }
        return !isLocked && access(url.path(percentEncoded: false), W_OK) != 0
    }

    func whyNobodyCanMove(_ url: URL) -> HoldBack? {
        whyNobodyCanMove(whose: Self.status(of: url))
    }

    private func whyNobodyCanMove(whose status: stat?) -> HoldBack? {
        if isOnAReadOnlyDisk { return .onAReadOnlyDisk }
        if !hasATrash { return .onADiskWithoutATrash }
        if let status, status.st_flags & UInt32(UF_IMMUTABLE) != 0 { return .locked }
        return isLocked ? .inALockedFolder : nil
    }

    func whyItStays(_ url: URL) -> HoldBack? {
        let status = Self.status(of: url)
        if let nobody = whyNobodyCanMove(whose: status) { return nobody }
        guard requiresPrivileges(toRemove: url, whose: status) else { return nil }
        // What macOS guards for privacy takes a permission of Peel, not an administrator.
        return [url, url.deletingLastPathComponent()].contains(where: FileAccess.isProtectedByPrivacy)
            ? nil : .beyondTheHelper
    }

    private static func status(of url: URL) -> stat? {
        var status = stat()
        return lstat(url.path(percentEncoded: false), &status) == 0 ? status : nil
    }

    /// True when a sticky folder keeps `user` from removing the item. Per `man 7 sticky`, only the item's
    /// owner, the folder's owner, or root may remove an item from a sticky folder.
    static func stickyFolderKeeps(itemOwnedBy item: uid_t, folderOwnedBy folder: uid_t, from user: uid_t) -> Bool {
        user != 0 && item != user && folder != user
    }
}
