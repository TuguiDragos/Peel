import Foundation
internal import PeelPrivileged

/// The search inside the folders of a location that belong to somebody else, where an app's files can sit: a crash
/// reporter's data folder, macOS's help cache, or a vendor's folder shared by several apps, such as
/// `VST3/Native Instruments`, `~/Library/<Vendor>` or `/Users/Shared/<Vendor>`. An uninstall and Orphaned Files
/// look inside the same folders this way, as deep and as far.
enum NestedSearch {
    /// What the search does with one entry of a folder it lists.
    enum Step<Item> {
        /// The entry is one of the things searched for.
        case take(Item)
        /// The entry is a folder to list in turn.
        case lookInside
        /// The entry may be one of the things searched for, but it couldn't be looked into to tell.
        case notKnown
        case pass
    }

    struct Findings<Item> {
        var found: [Item] = []
        /// Where the search stopped at a limit: the folder whose folders it did not all reach.
        var stoppedIn: URL?
        /// The folders it could not list, which may hold what it searched for.
        var unreadable: [URL] = []
        var silentEntries: [URL] = []
        var crowded: [CrowdedFolder] = []
    }

    /// The kinds of location whose folders are looked inside. In `/Users/Shared`, everything found is held back.
    static let kinds: Set<SearchLocation.Kind> = [
        .applicationSupport, .caches, .logs, .hiddenHomeFiles, .plugIns, .sharedFolder, .library,
    ]

    /// How many levels of folders are listed below a location's own entries.
    static let depth = 2

    /// The most folders listed per location. It is far more than a busy Application Support or Caches folder needs,
    /// and each listing is cheap.
    static let folderLimit = 5_000

    /// The most entries read per location, however they are spread over its folders.
    static let entryLimit = 50_000

    /// Lists `folders`, the entries of a location of `kind`, and every folder inside them that `visit` asks to look
    /// inside, `depth` levels down, at most `limit` folders and `entryLimit` entries in all, through `reads`. `opening`
    /// gets the names of the folders down to each one it lists, once, and `visit` what that answered with each entry.
    /// `visit` is told whether a folder it asks to look inside would still be listed. A folder of Apple's own, or one
    /// inside it, that cannot be listed is not returned, since it holds no other app's files.
    static func walk<Item, Opened>(
        inside folders: [URL],
        of kind: SearchLocation.Kind,
        limit: Int,
        entryLimit: Int = NestedSearch.entryLimit,
        reads: ScanReads = ScanReads(),
        opening: (_ folders: [String]) -> Opened,
        visit: (
            _ entry: URL, _ name: String, _ folder: Opened, _ parent: ParentAccess, _ canLookInside: Bool
        ) async -> Step<Item>
    ) async -> Findings<Item> {
        var findings = Findings<Item>()
        var pending = folders.map { (url: $0, path: [$0.lastPathComponent], isInsideApplesOwn: false) }
        var listed = 0
        var read = 0
        for level in 0..<depth {
            var deeper: [(url: URL, path: [String], isInsideApplesOwn: Bool)] = []
            for (folder, path, isInsideApplesOwn) in pending {
                // A canceled scan stops here, since nobody will read what it finds.
                guard !Task.isCancelled else { return findings }
                guard listed < limit, read < entryLimit else {
                    findings.stoppedIn = folder.deletingLastPathComponent()
                    return findings
                }
                listed += 1
                let folderName = folder.lastPathComponent
                let isApplesOwn = isInsideApplesOwn || ProtectedData.isApplesName(folderName)
                    || level == 0 && SystemFolders.keeps(folderName, in: kind)
                let names: [String]
                switch await reads.listing(of: folder) {
                case .names(let entries): names = entries
                case .missing: continue
                case .unreadable:
                    if !isApplesOwn { findings.unreadable.append(folder) }
                    continue
                case .holdsTooMany(let entries):
                    if !isApplesOwn { findings.crowded.append(CrowdedFolder(url: folder, entries: entries)) }
                    continue
                }
                read += names.count
                ScanCount.current?.add(names.count)

                let parent = await reads.parentAccess(folder)
                let opened = opening(path)
                let silent = await reads.silentEntries(among: names, in: folder)
                findings.silentEntries += silent.map { folder.appending(path: $0) }
                for name in names where !silent.contains(name) {
                    let entry = folder.appending(path: name)
                    switch await visit(entry, name, opened, parent, level + 1 < depth) {
                    case .take(let item): findings.found.append(item)
                    case .lookInside: deeper.append((entry, path + [name], isApplesOwn))
                    case .notKnown: findings.unreadable.append(entry)
                    case .pass: break
                    }
                }
            }
            pending = deeper
        }
        return findings
    }
}
