public import Foundation

public struct DuplicateScanOptions: Sendable, Hashable {
    /// The smallest copy Peel looks for unless another size is chosen, in the app and in `peel duplicates` alike.
    public static let defaultMinimumSize: Int64 = 100_000

    public var folders: [URL]
    /// Folders whose copies always stay, searched as well. A copy in one is never moved, and the copies of its group
    /// outside them may all go, since it keeps the same bytes on this Mac.
    public var keptFolders: [URL] = []
    public var kind = FileKind.any
    /// The fewest bytes a file holds, or a folder holds in all, to be compared. Never less than one: a copy of
    /// nothing frees nothing.
    public var minimumSize = defaultMinimumSize {
        didSet { minimumSize = max(1, minimumSize) }
    }

    public init(folders: [URL]) {
        self.folders = folders
    }
}

public enum DuplicateScanProgress: Sendable, Hashable {
    case listing(foldersFound: Int)
    /// `lookedAt` counts every item read, since the files found can stay at zero below the smallest size.
    case collecting(filesFound: Int, lookedAt: Int)
    case comparing(filesCompared: Int, filesToCompare: Int)
    case verifying(bytesRead: Int64, bytesToRead: Int64)
}

public struct DuplicateFile: Sendable, Hashable, Identifiable {
    public let url: URL
    public let size: Int64
    /// The bytes removing it would free: less than `size` for a hard link, an APFS clone, or a compressed or sparse
    /// file.
    public let reclaimableSize: Int64
    /// The space it takes on disk, less than `size` when it is compressed or sparse. Compared with
    /// `reclaimableSize`, it shows whether the file really shares blocks with something else.
    public let allocatedSize: Int64

    /// Removing it frees less than it takes, because something else holds the same blocks.
    public var sharesStorage: Bool {
        reclaimableSize < allocatedSize
    }
    let identity: FileIdentity
    /// Why the copy is listed but never moved: it syncs to the person's other devices, where a move to the Trash
    /// would remove it too. Nil for a copy that may move.
    public var heldBack: HoldBack? = nil
    /// What keeps a copy held back as `inTheCloud` in step with the other devices.
    public var syncedBy: SyncKeeper? = nil
    /// The developer tool that keeps a copy held back as `holdsWhatAToolKeeps` in a folder of its own.
    public var keptBy: String? = nil

    /// True for a copy that syncs through iCloud Drive or a cloud's File Provider, rather than through an app that
    /// keeps folders in step between devices, such as Syncthing.
    public var syncsThroughACloud: Bool {
        syncedBy == .cloud
    }

    public var id: URL { url }

    /// True for a copy in `/Users/Shared`, which every account on this Mac may use, so it isn't suggested for moving.
    public var isSharedWithEveryone: Bool {
        FileAccess.isSharedWithEveryone(url)
    }

    public var modificationDate: Date {
        identity.modificationDate
    }
}

public struct DuplicateGroup: Sendable, Hashable, Identifiable {
    /// The SHA-256 of the contents.
    public let id: String
    /// Identical files, the suggested one to keep first. A copy that syncs to other devices is among them, held
    /// back: it is shown and never moved.
    public let files: [DuplicateFile]

    public var size: Int64 {
        files.first?.size ?? 0
    }

    /// The copies that may move, in the order of `files`: the first of them is the one Peel keeps.
    public var movableFiles: [DuplicateFile] {
        files.filter { $0.heldBack == nil }
    }

    /// True when every copy syncs to other devices, so nothing in the group can be freed: the app lists such a
    /// group apart.
    public var everyCopySyncs: Bool {
        files.allSatisfy { $0.heldBack == .inTheCloud }
    }

    /// True when a copy that syncs to other devices is among the files, so the page says what such a copy means.
    public var holdsASyncedCopy: Bool {
        files.contains { $0.heldBack == .inTheCloud }
    }

    /// True when a copy stays for the Finder tags, comment, or resource fork the others lack.
    public var holdsACopyWithWhatOthersLack: Bool {
        files.contains { $0.heldBack == .keepsWhatTheOthersLack }
    }

    public var holdsACopyInAFolderYouKeep: Bool {
        files.contains { $0.heldBack == .inAFolderYouKeep }
    }

    /// True when a copy stays on this Mac with the same bytes, for what the others lack or in a folder the person
    /// keeps, so every copy that may move can go. A copy that syncs or that a tool keeps is not one: another device
    /// or the tool can remove it.
    public var holdsACopyThatKeepsTheBytes: Bool {
        holdsACopyWithWhatOthersLack || holdsACopyInAFolderYouKeep
    }

    /// The copies Peel suggests moving: every one that may move but the first, which it keeps, or every one when a
    /// copy that stays keeps the bytes, and never one every account on this Mac may use.
    public var suggestedFiles: [DuplicateFile] {
        (holdsACopyThatKeepsTheBytes ? movableFiles : Array(movableFiles.dropFirst()))
            .filter { !$0.isSharedWithEveryone }
    }

    /// True when moving the suggested copies frees less than they take, since something else holds the same blocks.
    public var sharesStorage: Bool {
        // Asked at every redraw of the group's page, so working out the suggested copies waits until a copy shares any.
        files.contains(where: \.sharesStorage) && suggestedFiles.contains(where: \.sharesStorage)
    }

    /// True when the copies are on more than one disk, so what moving them frees is not all on one.
    public var isOnSeveralDisks: Bool {
        Set(files.map(\.identity.link.device)).count > 1
    }

    /// A scan lists a group while a copy of it may move, or while every copy syncs, which the page says apart.
    var isWorthListing: Bool {
        !movableFiles.isEmpty || everyCopySyncs
    }

    /// What moving the suggested copies would free, capped: a server can report any number of blocks.
    public var reclaimableSize: Int64 {
        suggestedFiles.map(\.reclaimableSize).cappedSum
    }
}

public struct DuplicateFolder: Sendable, Hashable, Identifiable {
    public let url: URL
    public let fileCount: Int
    public let size: Int64
    /// The bytes removing it would free, counted file by file as for a `DuplicateFile`.
    public let reclaimableSize: Int64
    /// A digest of every entry's name and file identity when scanned, checked again before the move so a folder
    /// that changed since is refused.
    let contents: String
    /// The same, with every status change time in it, so a file rewritten under its old dates since is seen.
    let entries: String
    /// The folders the scan never took for projects (`DuplicateFinder.neverProjects`), so the check before the
    /// move lists the folder the same way.
    let neverProjects: Set<String>

    public var id: URL { url }

    public var isSharedWithEveryone: Bool {
        FileAccess.isSharedWithEveryone(url)
    }
}

public struct DuplicateFolderGroup: Sendable, Hashable, Identifiable {
    /// A SHA-256 of the names and contents of everything in the folders.
    public let id: String
    /// Folders holding identical contents, the suggested one to keep first.
    public let folders: [DuplicateFolder]

    public var size: Int64 {
        folders.first?.size ?? 0
    }

    public var fileCount: Int {
        folders.first?.fileCount ?? 0
    }

    /// Every folder but the first, never one in `/Users/Shared`.
    public var suggestedFolders: [DuplicateFolder] {
        folders.dropFirst().filter { !$0.isSharedWithEveryone }
    }

    public var reclaimableSize: Int64 {
        suggestedFolders.map(\.reclaimableSize).cappedSum
    }

    public func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        return folders.contains { SearchText.matches($0.url.path(percentEncoded: false), query) }
    }
}

public struct DuplicateScan: Sendable {
    public let groups: [DuplicateGroup]
    /// A file inside one of these is never listed in `groups` as well.
    public var folderGroups: [DuplicateFolderGroup] = []
    public let unreadableLocations: [URL]
    /// Chosen folders that were not scanned, each with why: in the cloud, app data, a package, outside the home
    /// folder, a repository, or not there.
    public var skippedLocations: [FolderSetAside] = []
    /// True when macOS privacy protection refused one of the unreadable folders, which Full Disk Access would
    /// allow. It stays false for a folder locked by ordinary permissions, or one that is missing.
    public var needsFullDiskAccess = false
    /// True when the exclusions couldn't be read, so the scan compared nothing.
    public var exclusionsNotKnown = false
    /// Files the scan found and could not read, so it compared them with nothing.
    public var unreadFiles: [URL] = []

    /// A chosen folder the scan did not look in, and why.
    public struct FolderSetAside: Sendable, Hashable {
        public let url: URL
        public let reason: DuplicateFinder.Refusal

        public init(url: URL, reason: DuplicateFinder.Refusal) {
            self.url = url
            self.reason = reason
        }
    }

    /// The folders Peel could not read or skipped, where duplicates may still be, whatever else it found.
    public var notLookedIn: [URL] {
        unreadableLocations + skippedLocations.map(\.url) + unreadFiles
    }

    /// True when no duplicates were found but some of what was asked for could not be read or was skipped, even
    /// one locked folder at any depth. Duplicates may then exist where Peel could not look.
    public var readNothing: Bool {
        groups.isEmpty && folderGroups.isEmpty && !notLookedIn.isEmpty
    }

    /// What moving every group's suggested copies and folders would free.
    public var reclaimableSize: Int64 {
        (groups.map(\.reclaimableSize) + folderGroups.map(\.reclaimableSize)).cappedSum
    }

    /// The copies each group suggests moving. A copy that stays is never suggested.
    public var suggestedSelection: Set<URL> {
        Set(groups.flatMap { $0.suggestedFiles.map(\.url) })
    }

    public var suggestedFolderSelection: Set<URL> {
        Set(folderGroups.flatMap { $0.suggestedFolders.map(\.url) })
    }

    /// What a scan run under `exclusions` would have left out: every copy or folder that is excluded or sits
    /// inside something excluded, and every folder that holds something excluded. It runs off the caller's actor,
    /// since each check resolves links on disk and a scan can list a hundred thousand copies.
    @concurrent
    public func excluded(by exclusions: Exclusions) async -> Set<URL> {
        guard !exclusions.isEmpty else { return [] }
        let files = groups.flatMap(\.files).map(\.url).filter(exclusions.excludes)
        let folders = folderGroups.flatMap(\.folders).map(\.url).filter {
            exclusions.excludes($0) || exclusions.holds($0)
        }
        return Set(files + folders)
    }

    /// How many groups have a copy or a folder to suggest.
    public var groupsWithSomethingToMove: Int {
        groups.count { !$0.suggestedFiles.isEmpty } + folderGroups.count { !$0.suggestedFolders.isEmpty }
    }

    /// Why no copy would move, for a scan that found copies and suggests none of them.
    public enum NothingMoves: Sendable {
        /// In every group a copy syncs to other devices.
        case everyOtherCopySyncs
        /// In every group a copy is in `/Users/Shared`, which every account on this Mac may use.
        case theOthersAreShared
        /// The copies stay for reasons that differ from group to group.
        case theOthersStay
    }

    /// Why nothing would move, or nil when something would or nothing was found.
    public var whyNothingMoves: NothingMoves? {
        guard !groups.isEmpty || !folderGroups.isEmpty, groupsWithSomethingToMove == 0 else { return nil }
        // A folder that syncs to other devices is never offered.
        if folderGroups.isEmpty, groups.allSatisfy(\.holdsASyncedCopy) { return .everyOtherCopySyncs }
        if groups.allSatisfy({ $0.files.contains(where: \.isSharedWithEveryone) }),
           folderGroups.allSatisfy({ $0.folders.contains(where: \.isSharedWithEveryone) }) {
            return .theOthersAreShared
        }
        return .theOthersStay
    }

    /// Returns `selection` limited to what this scan can still move: only files it lists, and never every copy of
    /// a group, which the move refuses. When every copy left in a group is selected, its first copy is kept.
    public func keepingOneOfEach(_ selection: Set<URL>) -> Set<URL> {
        Self.keepingOne(of: groups.map { $0.files.map(\.url) }, selection)
    }

    public func keepingOneOfEachFolder(_ selection: Set<URL>) -> Set<URL> {
        Self.keepingOne(of: folderGroups.map { $0.folders.map(\.url) }, selection)
    }

    /// The selection with what Peel suggests in `groups` and `folderGroups`, and nothing else of theirs. What is
    /// selected in the others stays.
    public func selectingRecommended(
        in groups: [DuplicateGroup], _ folderGroups: [DuplicateFolderGroup], files: Set<URL>, folders: Set<URL>
    ) -> (files: Set<URL>, folders: Set<URL>) {
        let cleared = deselecting(groups, folderGroups, files: files, folders: folders)
        return (
            cleared.files.union(groups.flatMap(\.suggestedFiles).map(\.url)),
            cleared.folders.union(folderGroups.flatMap(\.suggestedFolders).map(\.url))
        )
    }

    /// The selection with nothing in `groups` and `folderGroups`. What is selected in the others stays.
    public func deselecting(
        _ groups: [DuplicateGroup], _ folderGroups: [DuplicateFolderGroup], files: Set<URL>, folders: Set<URL>
    ) -> (files: Set<URL>, folders: Set<URL>) {
        (
            files.subtracting(groups.flatMap(\.files).map(\.url)),
            folders.subtracting(folderGroups.flatMap(\.folders).map(\.url))
        )
    }

    /// Whether the copy at `url` may be selected or deselected, given the `selected` copies of its group: one copy of
    /// every group always stays, so the last one not selected cannot be.
    public static func canChange(_ url: URL, among copies: [URL], selected: Set<URL>) -> Bool {
        canChange(url, staying: copies.count { !selected.contains($0) }, selected: selected)
    }

    /// `canChange(_:among:selected:)` with `staying`, the copies of the group not selected, counted once for the
    /// whole group: counted again for each copy, a group of thousands costs millions of lookups each time its page is
    /// drawn.
    public static func canChange(_ url: URL, staying: Int, selected: Set<URL>) -> Bool {
        selected.contains(url) || staying > 1
    }

    /// `canChange(_:among:selected:)` for a copy of `group`: one held back can never be selected, and it counts as a
    /// copy that stays for the others.
    public static func canChange(_ file: DuplicateFile, in group: DuplicateGroup, selected: Set<URL>) -> Bool {
        canChange(file, staying: staying(in: group, selected: selected), selected: selected)
    }

    public static func canChange(_ file: DuplicateFile, staying: Int, selected: Set<URL>) -> Bool {
        file.heldBack == nil && canChange(file.url, staying: staying, selected: selected)
    }

    public static func staying(in group: DuplicateGroup, selected: Set<URL>) -> Int {
        group.files.count { !selected.contains($0.url) }
    }

    private static func keepingOne(of groups: [[URL]], _ selection: Set<URL>) -> Set<URL> {
        Set(groups.flatMap { copies in
            let chosen = copies.filter(selection.contains)
            return chosen.count == copies.count ? Array(chosen.dropFirst()) : chosen
        })
    }

    /// The copies a removal left behind: moved, inside what moved, or, for a folder, holding what moved, so no longer
    /// the same as the others.
    public func copies(touchedBy moved: MovedItems) -> Set<URL> {
        Set((groups.flatMap(\.files).map(\.url) + folderGroups.flatMap(\.folders).map(\.url)).filter(moved.touches))
    }

    /// The copies no longer there in the groups holding any of `urls`, where another page may have taken one this page
    /// never had selected, even the one it keeps.
    public func copiesGone(inGroupsHolding urls: Set<URL>) -> Set<URL> {
        let files = groups.map { $0.files.map(\.url) }
        let folders = folderGroups.map { $0.folders.map(\.url) }
        return Set((files + folders).filter { $0.contains(where: urls.contains) }.joined().filter(\.isMissing))
    }

    /// The list without `gone`, with what stays selected of `files` and `folders`: only what it still lists, and
    /// never every copy of a group, since Peel always keeps one.
    public func narrowed(
        leavingOut gone: Set<URL>, files: Set<URL>, folders: Set<URL>
    ) -> (scan: DuplicateScan, files: Set<URL>, folders: Set<URL>) {
        let remaining = removing(gone)
        return (remaining, remaining.keepingOneOfEach(files), remaining.keepingOneOfEachFolder(folders))
    }

    public func removing(_ urls: Set<URL>) -> DuplicateScan {
        let remaining = groups.compactMap { group -> DuplicateGroup? in
            let files = group.files.filter { !urls.contains($0.url) }
            let left = DuplicateGroup(id: group.id, files: files)
            return files.count > 1 && left.isWorthListing ? left : nil
        }
        let remainingFolders = folderGroups.compactMap { group -> DuplicateFolderGroup? in
            let folders = group.folders.filter { !urls.contains($0.url) }
            return folders.count > 1 ? DuplicateFolderGroup(id: group.id, folders: folders) : nil
        }
        return DuplicateScan(
            groups: remaining,
            folderGroups: remainingFolders,
            unreadableLocations: unreadableLocations,
            skippedLocations: skippedLocations,
            needsFullDiskAccess: needsFullDiskAccess
        )
    }
}

extension DuplicateGroup {
    /// True when the path of any copy matches `query`, not only the copy the row shows, so a search finds a file
    /// wherever it sits in the group.
    public func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        // Only the path is searched: it already holds the name, and this runs on every keystroke.
        return files.contains { SearchText.matches($0.url.path(percentEncoded: false), query) }
    }
}
