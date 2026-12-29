import Darwin
import Foundation

/// Whether the user can take an item out of a folder, by the permissions and access control lists of both. A locked
/// item counts as one the user can take out: it needs no administrator, and its move says it is locked.
struct ParentAccess {
    let isWritable: Bool
    /// True when the folder is on a disk mounted to be read only (`access(2)` fails with `EROFS`), where nobody can
    /// move anything, an administrator included.
    let isOnAReadOnlyDisk: Bool
    /// macOS keeps no Trash on a disk that is not local, unless the home folder is on it: Finder deletes there at once.
    let hasATrash: Bool
    /// Nothing directly in a folder locked in Finder leaves it, whoever asks.
    let isLocked: Bool
    let isClosedByPrivacy: Bool

    init(_ url: URL) {
        let path = url.path(percentEncoded: false)
        var info = stat()
        let answer = access(path, W_OK)
        isWritable = answer == 0
        isOnAReadOnlyDisk = answer != 0 && errno == EROFS
        hasATrash = OwnDisks.networkDisk(of: PathPattern.comparablePath(of: url)) == nil
        isLocked = stat(path, &info) == 0 && info.st_flags & UInt32(UF_IMMUTABLE) != 0
        isClosedByPrivacy = answer != 0 && FullDiskAccess.whyUnlistable(url) == .privacy
    }

    enum Need {
        case nothing
        case anAdministrator
        /// macOS keeps it closed for privacy, to a program that runs as root too, until Peel has Full Disk Access.
        case fullDiskAccess
    }

    /// False for what an administrator can't move either.
    func requiresPrivileges(toRemove url: URL) -> Bool {
        need(toRemove: url, whose: Self.status(of: url)) == .anAdministrator
    }

    private func need(toRemove url: URL, whose status: stat?) -> Need {
        guard whyNobodyCanMove(whose: status) == nil else { return .nothing }
        guard isWritable else { return isClosedByPrivacy ? .fullDiskAccess : .anAdministrator }
        guard let status else { return .nothing }
        let path = url.path(percentEncoded: false)
        // The kernel's own answer, which knows a sticky folder and an access rule (`chmod +a`) that keeps the item.
        if faccessat(AT_FDCWD, path, _DELETE_OK, AT_SYMLINK_NOFOLLOW) != 0, errno == EACCES { return .anAdministrator }
        // The system's own lock keeps an administrator out too.
        let isLocked = status.st_flags & UInt32(SF_IMMUTABLE) != 0
        guard status.st_mode & S_IFMT == S_IFDIR, !isLocked, access(path, W_OK) != 0 else { return .nothing }
        return Self.need(ofAFolder: url, refusedWriting: errno)
    }

    static func need(
        ofAFolder url: URL, refusedWriting error: Int32,
        appManagementStopsAMove: Bool = AppManagement.stopsAMove
    ) -> Need {
        if FullDiskAccess.whyUnlistable(url) == .privacy { return .fullDiskAccess }
        // The refusal hides what the permissions say. A folder that changes place needs only this right of them, since
        // its `..` changes (`sys/unistd.h`).
        if error == EPERM, !appManagementStopsAMove, AppBundleLayout.isAnApp(url),
           faccessat(AT_FDCWD, url.path(percentEncoded: false), _APPEND_OK, AT_SYMLINK_NOFOLLOW) == 0 {
            return .nothing
        }
        return .anAdministrator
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
        switch need(toRemove: url, whose: status) {
        case .nothing: return nil
        case .fullDiskAccess: return .couldNotLookInside
        case .anAdministrator:
            // What macOS guards for privacy takes a permission of Peel, not an administrator.
            return [url, url.deletingLastPathComponent()].contains(where: FileAccess.isProtectedByPrivacy)
                ? nil : .beyondTheHelper
        }
    }

    private static func status(of url: URL) -> stat? {
        var status = stat()
        return lstat(url.path(percentEncoded: false), &status) == 0 ? status : nil
    }
}
