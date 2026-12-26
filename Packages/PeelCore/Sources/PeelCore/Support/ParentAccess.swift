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
    /// Who owns the folder, when it is sticky.
    let stickyOwner: uid_t?

    init(_ url: URL) {
        let path = url.path(percentEncoded: false)
        var info = stat()
        let answer = access(path, W_OK)
        isWritable = answer == 0
        isOnAReadOnlyDisk = answer != 0 && errno == EROFS
        stickyOwner = stat(path, &info) == 0 && info.st_mode & S_ISVTX != 0 ? info.st_uid : nil
    }

    /// False on a disk mounted to be read only, where an administrator can't move it either.
    func requiresPrivileges(toRemove url: URL) -> Bool {
        guard !isOnAReadOnlyDisk else { return false }
        guard isWritable else { return true }
        let path = url.path(percentEncoded: false)
        var info = stat()
        guard lstat(path, &info) == 0 else { return false }
        if let stickyOwner,
           Self.stickyFolderKeeps(itemOwnedBy: info.st_uid, folderOwnedBy: stickyOwner, from: getuid()) {
            return true
        }
        // A lock keeps an administrator out too, and the move says it is locked.
        let isLocked = info.st_flags & (UInt32(UF_IMMUTABLE) | UInt32(SF_IMMUTABLE)) != 0
        if info.st_mode & S_IFMT == S_IFDIR { return !isLocked && access(path, W_OK) != 0 }
        return false
    }

    /// Why `url` would stay in this folder, which a scan says before the person chooses it.
    func whyItStays(_ url: URL) -> HoldBack? {
        if isOnAReadOnlyDisk { return .onAReadOnlyDisk }
        if FileAccess.isLockedInFinder(url) { return .locked }
        guard requiresPrivileges(toRemove: url) else { return nil }
        let folder = url.deletingLastPathComponent()
        if FileAccess.isLockedInFinder(folder) { return .inALockedFolder }
        // What macOS guards for privacy takes a permission of Peel, not an administrator.
        return [url, folder].contains(where: FileAccess.isProtectedByPrivacy) ? nil : .beyondTheHelper
    }

    /// True when a sticky folder keeps `user` from removing the item. Per `man 7 sticky`, only the item's
    /// owner, the folder's owner, or root may remove an item from a sticky folder.
    static func stickyFolderKeeps(itemOwnedBy item: uid_t, folderOwnedBy folder: uid_t, from user: uid_t) -> Bool {
        user != 0 && item != user && folder != user
    }
}
