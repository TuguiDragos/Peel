import Darwin
public import Foundation

/// A record of what the helper itself moved to a Trash, and from where. A Put Back request comes from a
/// record that any process running as the user can rewrite, so the helper trusts none of it: it puts back
/// only an item this ledger knows, and only to the place it took it from. The ledger sits in a folder only
/// root can use, outside every folder the helper serves, so the helper can never be asked to move it.
public final class HelperLedger: Sendable {
    fileprivate struct Entry: Codable, Sendable {
        let path: String
        let identity: ItemIdentity
        /// The UUID of the volume the item was on. Its device number follows the order volumes mount in, so an
        /// item is known by this and its inode and birth time, and by its device number only when this is missing.
        let volume: String?
        let user: UInt32
        let date: Date

        func names(_ other: ItemIdentity, on otherVolume: String?) -> Bool {
            guard identity.inode == other.inode, identity.birth == other.birth else { return false }
            if let volume, let otherVolume { return volume == otherVolume }
            return identity == other
        }
    }

    /// Where every helper up to Peel 1.4.1 keeps its ledger. Without that folder it moves nothing, so a newer helper
    /// leaves a file in its place (`NewestHelper`).
    public static let earlierFolder = "/private/var/db/\(HelperIdentity.helperIdentifier)"
    public static let defaultFolder = earlierFolder + ".Ledger"
    public static let defaultURL = URL(filePath: defaultFolder + "/moved.plist")
    /// How many of the items it moved last the ledger keeps. An older one can no longer be put back by the helper.
    public static let entriesKept = 20_000

    private let url: URL
    private let maximumEntries: Int
    private let flush: @Sendable (String) -> Bool
    private let ahead: @Sendable (Int32) -> Bool
    /// One lock for every ledger in the process: the helper serves each connection on a queue of its own, and each
    /// request opens the ledger afresh, so a lock of each instance's own would let two requests overwrite each other.
    private static let lock = NSLock()

    /// Returns nil when the folder cannot be made private to the helper. Nothing should be moved then either,
    /// because an item moved without a record cannot be put back.
    public init?(
        at url: URL = HelperLedger.defaultURL,
        maximumEntries: Int = HelperLedger.entriesKept,
        flush: @escaping @Sendable (String) -> Bool = DriveFlush.file(at:),
        ahead: @escaping @Sendable (Int32) -> Bool = { DriveFlush.ahead(of: $0, acrossDrives: false) }
    ) {
        let folder = url.deletingLastPathComponent().path(percentEncoded: false)
        mkdir(folder, 0o700)
        guard Self.isTheHelpersOwn(folder) else { return nil }
        self.url = url
        self.maximumEntries = maximumEntries
        self.flush = flush
        self.ahead = ahead
    }

    /// Records `items` in one write, before any of them moves. Returns false when the write fails, and then
    /// nothing may move. Items are looked up later by identity, so their names in the Trash are not needed.
    public func record(_ items: [OpenItem], movedBy user: uid_t) -> Bool {
        Self.lock.withLock {
            let added = items.compactMap { item in
                item.identity.map { identity in
                    Entry(path: item.path, identity: identity, volume: Self.volume(of: item), user: user, date: .now)
                }
            }
            guard let entries = read() else { return false }
            let kept = entries.filter { entry in !added.contains { entry.names($0.identity, on: $0.volume) } }
            return write((kept + added).suffix(maximumEntries))
        }
    }

    /// Removes `items` from the ledger: those that did not move after all, and those that were put back. The write
    /// doesn't wait for the drive: a record left behind names an item that isn't in the Trash, so it moves nothing.
    public func forget(_ items: [OpenItem]) {
        Self.lock.withLock {
            let gone = items.compactMap { item in item.identity.map { ($0, Self.volume(of: item)) } }
            guard !gone.isEmpty, let entries = read() else { return }
            _ = write(entries.filter { entry in !gone.contains { entry.names($0.0, on: $0.1) } }, flushing: false)
        }
    }

    /// Sends a folder of an account in the ledger's place, such as one taken back out of the Trash by hand, to that
    /// account's Trash: its programs could have changed what it holds, so none of it is believed.
    static func sendBack(_ folder: String, homeDirectory: (uid_t) -> String?) {
        lock.withLock {
            var info = stat()
            guard lstat(folder, &info) == 0, info.st_mode & S_IFMT == S_IFDIR, info.st_uid != 0,
                  !isTheHelpersOwn(folder), case .success(let item) = OpenItem.at(folder)
            else { return }
            send(
                item.name, in: item.parent, calledThere: item.name, toTheTrashOf: info.st_uid,
                homeDirectory: homeDirectory
            )
        }
    }

    /// Takes over the folder an earlier helper kept its ledger in, so Put Back knows what that helper moved. Once this
    /// ledger has a folder, as after someone went back to an older Peel for a while, the earlier one is joined to it.
    static func takeOver(_ earlier: String, into folder: String) {
        lock.withLock {
            guard isTheHelpersOwn(earlier) else { return }
            if renamex_np(earlier, folder, UInt32(RENAME_EXCL)) == 0 { return }
            guard let theirs = HelperLedger(at: URL(filePath: earlier + "/moved.plist"))?.read(),
                  let ledger = HelperLedger(at: URL(filePath: folder + "/moved.plist")), let ours = ledger.read(),
                  ledger.write((theirs + ours).sorted { $0.date < $1.date }.suffix(ledger.maximumEntries))
            else { return }
            mkdir(folder + "/Staging", 0o700)
            for name in (try? FileManager.default.contentsOfDirectory(atPath: earlier + "/Staging")) ?? [] {
                rename("\(earlier)/Staging/\(name)", "\(folder)/Staging/\(name)")
            }
            rename(earlier, "\(folder)/Earlier-\(UUID().uuidString)")
        }
    }

    /// Moves the folder the ledger lives in to `trash` and returns where it went, or nil when there is none. It is
    /// for Remove Peel, just before the helper goes, since nothing else can move it, and it moves only a folder that
    /// is the helper's own and closed to everyone else, as the ledger keeps its folder.
    public static func moveFolder(
        _ folder: String = defaultFolder,
        into trash: DirectoryHandle,
        givingTo user: uid_t
    ) -> Result<String?, POSIXError> {
        moveFolder(folder, into: trash, givingTo: user) { folder, entry, owner in
            entry.map { folder.give($0, to: owner) } ?? folder.giveItself(to: owner)
        }
    }

    /// `moveFolder(_:into:givingTo:)`, where `changingOwner` gives `folder` itself, or the entry named inside it, to
    /// an account.
    static func moveFolder(
        _ folder: String,
        into trash: DirectoryHandle,
        givingTo user: uid_t,
        homeDirectory: (uid_t) -> String? = UserAuthorization.homeDirectory(of:),
        disk: String = AccountTrash.helpersDisk,
        changingOwner: (_ folder: DirectoryHandle, _ entry: String?, _ owner: uid_t) -> Bool
    ) -> Result<String?, POSIXError> {
        lock.withLock {
            recover(in: folder, homeDirectory: homeDirectory, disk: disk)
            switch OpenItem.at(folder) {
            case .failure(let error):
                return error.code == .ENOENT ? .success(nil) : .failure(error)
            case .success(let item):
                guard let mode = item.mode, mode & S_IFMT == S_IFDIR, mode & 0o077 == 0, item.owner == geteuid() else {
                    return .failure(POSIXError(.EPERM))
                }
                // Given to `user`, so emptying the Trash asks no password: the files here, while the folder is root's
                // and closed, as the Trash can't be listed; the folder once there, not the user's where root reads it.
                let inside = item.parent.child(item.name)
                let entries = ((try? FileManager.default.subpathsOfDirectory(atPath: item.path)) ?? [])
                    .filter { !$0.contains("Staging/") }
                func giveEntries(to owner: uid_t) {
                    guard let inside else { return }
                    for entry in entries {
                        _ = changingOwner(inside, entry, owner)
                    }
                }
                giveEntries(to: user)
                let names = TrashMover.names(for: item.name, inode: item.identity?.inode)
                let moved = TrashMover.place(item.name, from: item.parent, in: trash, as: names)
                    .map { (trash.path as NSString).appendingPathComponent($0) }
                switch moved {
                case .success: _ = inside.map { changingOwner($0, nil, user) }
                case .failure: giveEntries(to: geteuid())
                }
                return moved.map { $0 }
            }
        }
    }

    /// Runs `body` with `Staging`, a folder inside the ledger's that only the helper can reach, under the ledger's
    /// lock, so Remove Peel never moves it while an item is on its way through. Nil when it can't be kept so.
    func whileStaging<T>(_ body: (DirectoryHandle) -> T) -> T? {
        Self.lock.withLock {
            let staging = url.deletingLastPathComponent().path(percentEncoded: false) + "/Staging"
            mkdir(staging, 0o700)
            guard Self.isTheHelpersOwn(staging), let handle = try? DirectoryHandle.at(staging).get() else { return nil }
            return body(handle)
        }
    }

    /// Whether the helper can take anything to `trash`, or anything from the folder `item` is in: everything it moves
    /// passes through `Staging`, beside the ledger, and a rename never leaves its disk.
    func reaches(_ trash: DirectoryHandle) -> Bool {
        isOnTheLedgersDisk(trash.descriptor)
    }

    func reaches(_ item: OpenItem) -> Bool {
        isOnTheLedgersDisk(item.parent.descriptor)
    }

    private func isOnTheLedgersDisk(_ descriptor: Int32) -> Bool {
        var folder = stat(), other = stat()
        return lstat(url.deletingLastPathComponent().path(percentEncoded: false), &folder) == 0
            && fstat(descriptor, &other) == 0 && folder.st_dev == other.st_dev
    }

    /// `reaches(_:)` for the item at `path`, read from the folder it is in without opening anything, so Peel knows
    /// before it offers a move only the helper could make. True when either can't be read.
    public static func reaches(itemAt path: String) -> Bool {
        AccountTrash.areOnOneDisk((defaultFolder as NSString).deletingLastPathComponent, (path as NSString)
            .deletingLastPathComponent) != false
    }

    /// Moves what a move cut short left in `Staging` to the Trash of the account it was moving for.
    static func recoverStaged(
        in folder: String = defaultFolder,
        homeDirectory: (uid_t) -> String? = UserAuthorization.homeDirectory(of:),
        disk: String = AccountTrash.helpersDisk,
        trustedOwner: uid_t = 0
    ) {
        lock.withLock { recover(in: folder, homeDirectory: homeDirectory, disk: disk, trustedOwner: trustedOwner) }
    }

    private static func recover(
        in folder: String,
        homeDirectory: (uid_t) -> String?,
        disk: String,
        trustedOwner: uid_t = 0
    ) {
        let staging = folder + "/Staging"
        guard isTheHelpersOwn(folder), isTheHelpersOwn(staging), let handle = try? DirectoryHandle.at(staging).get()
        else { return }
        for entry in (try? FileManager.default.contentsOfDirectory(atPath: staging)) ?? [] {
            let parts = entry.split(separator: ".", maxSplits: 2).map(String.init)
            guard parts.count == 3, let user = uid_t(parts[0]) else { continue }
            send(
                entry, in: handle, calledThere: parts[2], toTheTrashOf: user,
                homeDirectory: homeDirectory, disk: disk, trustedOwner: trustedOwner
            )
        }
    }

    /// Renames `entry`, in a folder only root can change, into the Trash of `user`.
    private static func send(
        _ entry: String,
        in folder: DirectoryHandle,
        calledThere name: String,
        toTheTrashOf user: uid_t,
        homeDirectory: (uid_t) -> String?,
        disk: String = AccountTrash.helpersDisk,
        trustedOwner: uid_t = 0
    ) {
        guard
            let home = homeDirectory(user),
            let trash = PrivilegedPathPolicy(homeDirectory: home, disk: disk, trustedOwner: trustedOwner)
                .openTrash(ownedBy: user, making: true)
        else { return }
        let names = TrashMover.names(for: name, inode: folder.status(of: entry).map { UInt64($0.st_ino) })
        _ = TrashMover.place(entry, from: folder, in: trash, as: names)
    }

    private static func isTheHelpersOwn(_ folder: String) -> Bool {
        var info = stat()
        return lstat(folder, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR && info.st_uid == geteuid()
            && info.st_mode & 0o077 == 0
    }

    public struct Unreadable: Error {}

    /// What the ledger holds, read once, so a batch of Put Backs reads it once rather than once an item.
    public struct Snapshot: Sendable {
        fileprivate let entries: [Entry]

        /// The place `item` was taken from, when this helper took it on behalf of `user`.
        public func origin(of item: OpenItem, movedBy user: uid_t) -> String? {
            guard let identity = item.identity else { return nil }
            let volume = HelperLedger.volume(of: item)
            return entries.last { $0.names(identity, on: volume) && $0.user == user }?.path
        }
    }

    public func snapshot() throws(Unreadable) -> Snapshot {
        guard let entries = Self.lock.withLock({ read() }) else { throw Unreadable() }
        return Snapshot(entries: entries)
    }

    fileprivate static func volume(of item: OpenItem) -> String? {
        var info = statfs()
        guard fstatfs(item.parent.descriptor, &info) == 0 else { return nil }
        let mount = withUnsafeBytes(of: info.f_mntonname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let volume = URL(filePath: mount, directoryHint: .isDirectory)
        return (try? volume.resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString
    }

    /// The entries, or nil when the ledger is there and cannot be read: then nothing moves and nothing goes back.
    /// A ledger that is not a list of entries is set aside and a new one begins; an entry that makes no sense is
    /// left out.
    private func read() -> [Entry]? {
        var info = stat()
        if lstat(url.path(percentEncoded: false), &info) != 0 {
            return errno == ENOENT ? [] : nil
        }
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let entries = try? PropertyListDecoder().decode([Readable].self, from: data) else {
            return DamagedFile.setAside(url) == nil ? nil : []
        }
        return entries.compactMap(\.entry)
    }

    private struct Readable: Decodable {
        let entry: Entry?

        init(from decoder: any Decoder) throws {
            entry = try? Entry(from: decoder)
        }
    }

    /// launchd runs one helper at a time, so one name beside the ledger is enough for the new one on its way.
    private func write(_ entries: some Sequence<Entry>, flushing: Bool = true) -> Bool {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(Array(entries)) else { return false }
        let path = url.path(percentEncoded: false)
        guard Self.write(data, to: path, through: path + ".new", mode: 0o600, ahead: ahead) else { return false }
        return !flushing || flush(path)
    }

    /// Writes `data` to the file `beside`, in a folder only the helper can reach, and renames it to `path` once its
    /// bytes are on the drive ahead of the rename, so a power cut leaves the old file or the new one, never the name
    /// over bytes the drive never wrote.
    static func write(
        _ data: Data,
        to path: String,
        through beside: String,
        mode: mode_t,
        ahead: (Int32) -> Bool = { DriveFlush.ahead(of: $0, acrossDrives: false) }
    ) -> Bool {
        let descriptor = open(beside, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC, mode)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        guard writeWhole(data, to: descriptor), fchmod(descriptor, mode) == 0, ahead(descriptor),
              rename(beside, path) == 0
        else {
            // Kept empty for the next write rather than deleted.
            ftruncate(descriptor, 0)
            return false
        }
        return true
    }

    private static func writeWhole(_ data: Data, to descriptor: Int32) -> Bool {
        data.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return true }
            var offset = 0
            while offset < bytes.count {
                let written = Darwin.write(descriptor, start + offset, bytes.count - offset)
                if written < 0 {
                    guard errno == EINTR else { return false }
                    continue
                }
                offset += written
            }
            return true
        }
    }
}
