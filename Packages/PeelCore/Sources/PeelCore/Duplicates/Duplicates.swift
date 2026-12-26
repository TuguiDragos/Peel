public import Foundation
internal import PeelPrivileged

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

/// What finds a copy by its place in a folder of its own, so the copy stays there.
public enum CopyKeeper: Sendable, Hashable {
    case developerTool(String)
    case app(AppWithItsOwnFolder)

    public var name: String {
        switch self {
        case .developerTool(let name): name
        case .app(let app): app.name
        }
    }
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
    /// Why the copy is listed but never moved, or nil for one that may move.
    public var heldBack: HoldBack? = nil
    /// What keeps a copy held back as `inTheCloud` in step with the other devices.
    public var syncedBy: SyncKeeper? = nil
    /// What keeps a copy held back as `holdsWhatAToolKeeps` in a folder of its own.
    public var keptBy: CopyKeeper? = nil
    /// Its Finder tags, its comment, and its resource fork, to compare (`FileExtras`).
    var extras: [UInt8] = []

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

    var holdsASyncedCopy: Bool {
        files.contains { $0.heldBack == .inTheCloud }
    }

    /// True when a copy stays on this Mac with the same bytes, for what the others lack, in a folder the person keeps,
    /// or as the first, which Peel keeps anyway and nothing can move, so every copy that may move can go. A copy that
    /// syncs or that a tool keeps is not one: another device or the tool can remove it.
    public var holdsACopyThatKeepsTheBytes: Bool {
        files.contains { $0.heldBack == .keepsWhatTheOthersLack || $0.heldBack == .inAFolderYouKeep }
            || files.first?.heldBack?.cannotLeaveItsFolder == true
    }

    /// The copies Peel suggests moving: every one that may move but the first, which it keeps, or every one when a
    /// copy that stays keeps the bytes, and never one every account on this Mac may use.
    public var suggestedFiles: [DuplicateFile] {
        (holdsACopyThatKeepsTheBytes ? movableFiles : Array(movableFiles.dropFirst()))
            .filter { !$0.isSharedWithEveryone }
    }

    var selectableRows: SelectableRows<URL> {
        SelectableRows(
            rows: files.map(\.url), selectable: movableFiles.map(\.url), recommended: suggestedFiles.map(\.url)
        )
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

    /// The group as the scan found it, with why each copy stays while the person keeps the copies in `kept`. That a
    /// copy syncs, or is looked for by its place, says more than that.
    func judged(keeping kept: Set<String>) -> DuplicateGroup {
        var files = files
        for index in files.indices where !kept.isEmpty {
            let reason = files[index].heldBack, path = DuplicateFinder.path(of: files[index].url)
            if reason != .inTheCloud, reason != .holdsWhatAToolKeeps,
               kept.contains(where: { PathComponents.isPath(path, inside: $0) }) {
                files[index].heldBack = .inAFolderYouKeep
            }
        }
        // A copy with extras the others lack stays: the first with each such set, unless a copy that stays keeps it.
        if files.contains(where: { $0.extras != files[0].extras }) {
            var keptExtras = Set(files.filter { $0.heldBack != nil }.map(\.extras))
            for index in files.indices where !files[index].extras.isEmpty {
                guard keptExtras.insert(files[index].extras).inserted else { continue }
                files[index].heldBack = .keepsWhatTheOthersLack
            }
        }
        return DuplicateGroup(id: id, files: files)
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
    public var heldBack: HoldBack? = nil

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

    /// Every folder that may move but the first, or every one while the person keeps another, never one in
    /// `/Users/Shared`.
    public var suggestedFolders: [DuplicateFolder] {
        let mayGo = folders.contains { $0.heldBack == .inAFolderYouKeep } ? folders[...] : folders.dropFirst()
        return mayGo.filter { $0.heldBack == nil && !$0.isSharedWithEveryone }
    }

    var selectableRows: SelectableRows<URL> {
        SelectableRows(
            rows: folders.map(\.url), selectable: folders.filter { $0.heldBack == nil }.map(\.url),
            recommended: suggestedFolders.map(\.url)
        )
    }

    /// The group as the scan found it, judged as a `DuplicateGroup` is. None of it goes when a folder of it holds one
    /// of `kept`: moved whole, it would take copies the person keeps.
    func judged(keeping kept: Set<String>) -> DuplicateFolderGroup {
        guard !kept.isEmpty else { return self }
        let paths = folders.map { DuplicateFinder.path(of: $0.url) }
        let holdsOne = paths.contains { path in kept.contains { PathComponents.isPath($0, inside: path) } }
        var folders = folders
        for (index, path) in paths.enumerated()
        where holdsOne || kept.contains(where: { PathComponents.isPath(path, atOrInside: $0) }) {
            folders[index].heldBack = .inAFolderYouKeep
        }
        return DuplicateFolderGroup(id: id, folders: folders)
    }

    /// A scan lists a group while a folder of it may move.
    var isWorthListing: Bool {
        folders.count > 1 && folders.contains { $0.heldBack == nil }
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
    public private(set) var groups: [DuplicateGroup]
    /// A file inside one of these is never listed in `groups` as well.
    public private(set) var folderGroups: [DuplicateFolderGroup] = []
    public let unreadableLocations: [URL]
    /// Chosen folders that were not scanned, each with why: in the cloud, app data, a package, outside the home
    /// folder, a repository, or not there.
    public var skippedLocations: [FolderSetAside] = []
    public var needsFullDiskAccess = false
    /// True when the exclusions couldn't be read, so the scan compared nothing.
    public var exclusionsNotKnown = false
    /// Files the scan found and could not read, so it compared them with nothing.
    public var unreadFiles: [URL] = []
    /// Every group as the scan found it, whatever folders the person keeps, from which the lists are judged.
    private(set) var found: (groups: [DuplicateGroup], folderGroups: [DuplicateFolderGroup])?
    /// The folders whose copies the person keeps, as `DuplicateFinder.path(of:)` writes them.
    private(set) var kept: Set<String> = []
    /// The groups found and not listed, since every copy in them stays.
    private(set) var notListed: (groups: [DuplicateGroup], folderGroups: [DuplicateFolderGroup]) = ([], []) {
        didSet { leftOut = LeftOut(notListed.groups, notListed.folderGroups) }
    }
    public private(set) var leftOut: LeftOut?

    public struct LeftOut: Sendable, Hashable {
        public let groups: Int
        public let reasons: Set<HoldBack>
        public let keepers: [String]

        init?(_ files: [DuplicateGroup], _ folders: [DuplicateFolderGroup]) {
            groups = files.count + folders.count
            guard groups > 0 else { return nil }
            let copies = files.flatMap(\.files)
            reasons = Set(copies.compactMap(\.heldBack) + folders.flatMap(\.folders).compactMap(\.heldBack))
            keepers = Set(copies.compactMap(\.keptBy?.name))
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
    }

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
        let all = found ?? (groups, folderGroups)
        let files = all.groups.flatMap(\.files).map(\.url).filter(exclusions.excludes)
        let folders = all.folderGroups.flatMap(\.folders).map(\.url).filter {
            exclusions.excludes($0) || exclusions.holds($0)
        }
        return Set(files + folders)
    }

    func judged(keeping kept: Set<String>) -> DuplicateScan {
        var scan = self
        let found = found ?? (groups, folderGroups)
        scan.found = found
        scan.kept = kept
        let groups = found.groups.map { $0.judged(keeping: kept) }
        let folderGroups = found.folderGroups.map { $0.judged(keeping: kept) }
        scan.groups = Self.mostFirst(groups.filter(\.isWorthListing)) { ($0.reclaimableSize, $0.size, $0.id) }
        scan.folderGroups = Self.mostFirst(folderGroups.filter(\.isWorthListing)) {
            ($0.reclaimableSize, $0.size, $0.id)
        }
        scan.notListed = (groups.filter { !$0.isWorthListing }, folderGroups.filter { !$0.isWorthListing })
        return scan
    }

    private static func mostFirst<Group>(_ groups: [Group], by order: (Group) -> (Int64, Int64, String)) -> [Group] {
        groups.map { (group: $0, order: order($0)) }
            .sorted { ($0.order.0, $0.order.1, $1.order.2) > ($1.order.0, $1.order.1, $0.order.2) }
            .map(\.group)
    }

    /// The scan once the person keeps the copies in `folder`, or no longer does, with what stays selected: a group left
    /// as Peel suggested takes the new suggestion, and any other loses only what stays now.
    @concurrent
    public func keeping(
        _ isKept: Bool, copiesIn folder: URL, files: Set<URL>, folders: Set<URL>
    ) async -> (scan: DuplicateScan, files: Set<URL>, folders: Set<URL>) {
        let paths = await DuplicateFinder.paths(to: folder)
        let scan = judged(keeping: isKept ? kept.union(paths) : kept.subtracting(paths))
        let before = selectable, now = scan.selectable
        return (
            scan, Self.following(files, from: before.files, to: now.files),
            Self.following(folders, from: before.folders, to: now.folders)
        )
    }

    private var selectable: (files: [(String, SelectableRows<URL>)], folders: [(String, SelectableRows<URL>)]) {
        (groups.map { ($0.id, $0.selectableRows) }, folderGroups.map { ($0.id, $0.selectableRows) })
    }

    private static func following(
        _ selection: Set<URL>, from earlier: [(String, SelectableRows<URL>)], to groups: [(String, SelectableRows<URL>)]
    ) -> Set<URL> {
        let earlier = Dictionary(earlier) { first, _ in first }
        return Set(groups.flatMap { id, rows -> [URL] in
            guard let before = earlier[id] else { return rows.recommended }
            let chosen = before.rows.filter(selection.contains)
            return chosen == before.recommended ? rows.recommended : chosen.filter(rows.selectable.contains)
        })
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

    /// Whether the copy at `url` may be selected or deselected: one copy of every group always stays, so the last one
    /// not selected cannot be. `staying`, the copies of the group not selected, is counted once for the whole group:
    /// counted again for each copy, a group of thousands costs millions of lookups each time its page is drawn.
    static func canChange(_ url: URL, staying: Int, selected: Set<URL>) -> Bool {
        selected.contains(url) || staying > 1
    }

    /// Whether a copy of `group` may be selected or deselected: one held back never may, and it counts as a copy that
    /// stays for the others.
    public static func canChange(_ file: DuplicateFile, in group: DuplicateGroup, selected: Set<URL>) -> Bool {
        canChange(file, staying: staying(in: group, selected: selected), selected: selected)
    }

    public static func canChange(_ file: DuplicateFile, staying: Int, selected: Set<URL>) -> Bool {
        file.heldBack == nil && canChange(file.url, staying: staying, selected: selected)
    }

    public static func canChange(_ folder: DuplicateFolder, staying: Int, selected: Set<URL>) -> Bool {
        folder.heldBack == nil && canChange(folder.url, staying: staying, selected: selected)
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
        let all = found ?? (groups, folderGroups)
        let copies = all.groups.flatMap(\.files).map(\.url) + all.folderGroups.flatMap(\.folders).map(\.url)
        return Set(copies.filter(moved.touches))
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
        func left(of groups: [DuplicateGroup]) -> [DuplicateGroup] {
            groups.map { DuplicateGroup(id: $0.id, files: $0.files.filter { !urls.contains($0.url) }) }
                .filter { $0.files.count > 1 }
        }
        func left(of groups: [DuplicateFolderGroup]) -> [DuplicateFolderGroup] {
            groups.map { DuplicateFolderGroup(id: $0.id, folders: $0.folders.filter { !urls.contains($0.url) }) }
                .filter { $0.folders.count > 1 }
        }
        let files = left(of: groups + notListed.groups), folders = left(of: folderGroups + notListed.folderGroups)
        var scan = self
        scan.groups = files.filter(\.isWorthListing)
        scan.folderGroups = folders.filter(\.isWorthListing)
        scan.notListed = (files.filter { !$0.isWorthListing }, folders.filter { !$0.isWorthListing })
        scan.found = found.map { (left(of: $0.groups), left(of: $0.folderGroups)) }
        return scan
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
